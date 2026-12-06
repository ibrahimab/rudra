import 'dart:async';

import '../states/workflows_state.dart';
import 'workflow_commit_channel.dart';

/// Observes authoritative workflow state after committed changes.
///
/// Each subscription registers for notifications before restoring its initial
/// state. A change overlapping restoration causes another authoritative read.
///
/// State is reconstructed by the supplied SDK reader, not by independently
/// applying workflow events in this observer.
///
/// Observation never processes commands or modifies persistence.
///
/// Use the owner-scoped `application` and `persistence` supplied by the same
/// host composition. `trusted_os_user_id` is that composition's resolved OS
/// user ID.
///
/// Example:
/// ```dart
/// final observer = WorkflowStateObserver(
///   read_state: application.read_state,
///   commits: persistence.workflow_commit_subscriber,
///   os_user_id: trusted_os_user_id,
/// );
///
/// final state = await observer.observe().first; // returns: WorkflowsState
/// final workflow_id = state.current_workflow?.identity.workflow_id;
/// ```
final class WorkflowStateObserver {
  /// Creates an owner-scoped workflow-state observer.
  ///
  /// [read_state] restores validated, committed workflow state.
  /// [commits] supplies owner-scoped persistence change notifications.
  /// [os_user_id] is an authenticated owner from trusted composition.
  ///
  /// Throws [ArgumentError] when [os_user_id] is blank.
  /// Construction does not subscribe, read persistence or process commands.
  WorkflowStateObserver({
    required Future<WorkflowsState> Function() read_state,
    required WorkflowCommitSubscriber commits,
    required String os_user_id,
  }) : _read_state = read_state,
       _commits = commits,
       _os_user_id = os_user_id {
    if (os_user_id.trim().isEmpty) {
      throw ArgumentError.value(os_user_id, 'os_user_id');
    }
  }

  /// Authoritative, read-only workflow state restoration operation.
  final Future<WorkflowsState> Function() _read_state;

  /// Persistence-backed notification source for committed workflow changes.
  final WorkflowCommitSubscriber _commits;

  /// Authenticated owner used to scope commit notifications.
  final String _os_user_id;

  /// Observes verified initial state and subsequent committed changes.
  ///
  /// Each listener owns its subscription and reconciliation lifecycle.
  /// Rapid changes may be coalesced into the latest verified snapshot.
  ///
  /// Restoration or notification-source failures terminate observation
  /// with a stream error.
  ///
  /// Cancellation prohibits further publication immediately and completes
  /// after notification cancellation and outstanding restoration have
  /// both settled.
  Stream<WorkflowsState> observe() => Stream<WorkflowsState>.multi(_listen);

  /// Creates a single refreshable observation for trusted host composition.
  ///
  /// The host coordinates its stream with any other required domain inputs.
  /// This observer continues to own all workflow restoration and ordering.
  WorkflowStateObservation create_observation() =>
      WorkflowStateObservation._(this);

  /// Starts one subscription using [controller] for workflow snapshots.
  ///
  /// [observation] optionally exposes a fresh-read barrier on the same
  /// reconciliation lane for a host's explicit state queries.
  void _listen(
    MultiStreamController<WorkflowsState> controller, {
    WorkflowStateObservation? observation,
  }) {
    var active = true;
    var change_number = 0;
    var published_change = 0;
    var started_read = 0;
    var accepted_read = 0;
    var requested_read = 0;
    var progress = Completer<void>();
    WorkflowsState? current;
    Object? failure;
    StackTrace? failure_stack;

    StreamSubscription<void>? commit_subscription;
    Future<void>? reconciliation;
    Future<void>? stopping;

    // Release every refresh waiter so it can check its own read barrier.
    void signal_progress() {
      final previous = progress;
      progress = Completer<void>();
      previous.complete();
    }

    Future<void> stop() {
      if (active) {
        active = false;
        signal_progress();
      }

      // Schedule disposal independently of reconciliation so a failure
      // originating inside restoration cannot await its own completion.
      return stopping ??= Future<void>.microtask(() async {
        try {
          await commit_subscription?.cancel();
        } finally {
          await reconciliation;
        }
      });
    }

    void fail(Object error, StackTrace stack_trace) {
      if (!active) return;

      failure = error;
      failure_stack = stack_trace;
      final drained = stop();
      controller.addErrorSync(error, stack_trace);

      unawaited(
        drained.then<void>(
          (_) => controller.closeSync(),
          onError: (Object error, StackTrace stack_trace) {
            controller.addErrorSync(error, stack_trace);
            controller.closeSync();
          },
        ),
      );
    }

    Future<void> reconcile() async {
      try {
        while (active) {
          final reading = ++started_read;
          final observed_change = change_number;
          final restored = await _read_state();

          if (!active) return;

          // A commit observed during replay supersedes the read. Even a
          // waiting explicit query must use the next reconciled result.
          if (observed_change != change_number) continue;

          // Preserve commit-driven publications, including changes that
          // coalesce to the previous selection. A manual revalidation of the
          // same immutable workflow version needs no new publication.
          final previous = current;
          if (previous == null ||
              published_change != observed_change ||
              !_same_current_workflow(previous, restored)) {
            current = restored;
            published_change = observed_change;

            // Hand the workflow value to composite publication before
            // releasing fresh readers waiting for this restoration.
            controller.addSync(restored);
          }

          accepted_read = reading;
          signal_progress();

          // A refresh admitted during this read requires one more read.
          if (requested_read <= accepted_read &&
              observed_change == change_number) {
            return;
          }
        }
      } catch (error, stack_trace) {
        fail(error, stack_trace);
      } finally {
        reconciliation = null;
      }
    }

    void schedule_reconciliation() {
      if (!active || reconciliation != null) return;

      // Retain the operation before restoration begins, making it
      // available to the cancellation and disposal boundary.
      reconciliation = Future<void>.microtask(reconcile);
    }

    Future<void> refresh() async {
      // Concurrent fresh reads can share a restoration that begins after
      // their admission. A read already in flight cannot satisfy a new query.
      final required_read = requested_read = started_read + 1;
      schedule_reconciliation();

      while (active && accepted_read < required_read) {
        await progress.future;
      }

      if (!active) {
        Error.throwWithStackTrace(
          failure ?? StateError('Workflow state observation is unavailable.'),
          failure_stack ?? StackTrace.current,
        );
      }
    }

    controller.onCancel = stop;
    observation?._refresh = refresh;

    try {
      // Establish notification observation before initial restoration.
      commit_subscription = _commits
          .watch(os_user_id: _os_user_id)
          .listen(
            (_) {
              change_number++;
              schedule_reconciliation();
            },
            onError: fail,
            onDone: () {
              fail(
                StateError('Workflow commit observation became unavailable.'),
                StackTrace.current,
              );
            },
          );
    } catch (error, stack_trace) {
      fail(error, stack_trace);
      return;
    }

    schedule_reconciliation();
  }

  /// Compares selections from independently validated [first] and [second].
  ///
  /// A committed workflow identity and version identify immutable journal
  /// evidence. Two verified absences also represent the same selection.
  static bool _same_current_workflow(
    WorkflowsState first,
    WorkflowsState second,
  ) {
    final previous = first.current_workflow;
    final restored = second.current_workflow;

    return previous?.identity.workflow_id == restored?.identity.workflow_id &&
        previous?.version == restored?.version;
  }
}

/// One refreshable observation owned by trusted host composition.
///
/// [states] may be listened to once. Subscribe before refreshing and await
/// cancellation before releasing workflow persistence. Refreshing and listening
/// use one owner-scoped reconciliation lane.
///
/// Host composition can refresh the workflow input before serving a composite
/// state read, then release the observation at publication shutdown.
///
/// `observer` is the owner-scoped WorkflowStateObserver. `on_state` accepts
/// its snapshots. Keep the listener active while requesting a fresh read.
///
/// Example:
/// ```dart
/// final observation = observer.create_observation(); // returns: WorkflowStateObservation
/// final subscription = observation.states.listen(on_state);
/// // returns: StreamSubscription<WorkflowsState>
/// try {
///   await observation.refresh();
/// } finally {
///   await subscription.cancel();
/// }
/// ```
final class WorkflowStateObservation {
  /// Creates an inactive observation from the configured [_observer].
  WorkflowStateObservation._(this._observer);

  /// Owner-scoped workflow restoration and change detection.
  final WorkflowStateObserver _observer;

  /// Active query barrier, installed when [states] is listened to.
  Future<void> Function()? _refresh;

  /// Initial and subsequent validated workflow state for the trusted owner.
  ///
  /// A second subscription fails with [StateError].
  late final Stream<WorkflowsState> states = Stream<WorkflowsState>.multi((
    controller,
  ) {
    if (_refresh != null) {
      controller.addError(StateError('Workflow state is already observed.'));
      unawaited(controller.close());
      return;
    }

    _observer._listen(controller, observation: this);
  });

  /// Revalidates workflow state on the same lane as commit reconciliation.
  ///
  /// Completes after a read begun after this call has been accepted. An
  /// updated selection is emitted synchronously to the active consumer before
  /// this future completes. An unchanged selection retains its prior value.
  ///
  /// Throws [StateError] before startup or after cancellation. Restoration
  /// and source failures propagate to both the stream and waiting readers.
  Future<void> refresh() async {
    final read = _refresh;
    if (read == null) {
      throw StateError('Workflow state observation has not started.');
    }

    await read();
  }
}
