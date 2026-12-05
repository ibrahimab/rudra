import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_sdk/src/workflow/observation/workflow_state_observer.dart';
import 'package:test/test.dart';

import '../fixtures/synthetic_state_slices.dart';

/// Exercises independent state feeds without transport or persistence.
void main() {
  final absent = WorkflowsState(current_workflow: null);
  final active = WorkflowsState(
    current_workflow: WorkflowStateMachine(runtime: WorkflowRuntime.standard())
        .transition(
          state: null,
          event: WorkflowStartedEvent(
            identity: WorkflowIdentity(
              workflow_id: 'workflow-1',
              os_user_id: 'owner',
              target_id: 'local-macos',
              root: TargetPath('/workspace'),
            ),
          ),
        ),
  );
  const idle = _Activity(0);
  const working = _Activity(1);
  const finished = _Activity(2);

  late StreamController<WorkflowsState> workflows;
  late StreamController<_Activity> activity;
  late Stream<_Composite> composite;

  setUp(() {
    workflows = StreamController<WorkflowsState>.broadcast();
    activity = StreamController<_Activity>.broadcast();
    composite = _compose(() => workflows.stream, () => activity.stream);
  });

  tearDown(() async {
    await Future.wait([workflows.close(), activity.close()]);
  });

  test('waits for all inputs and takes their latest initial values', () async {
    final values = <_Composite>[];
    final subscription = composite.listen(values.add);
    addTearDown(subscription.cancel);

    activity
      ..add(idle)
      ..add(working);
    await _flush();
    expect(values, isEmpty);

    workflows.add(absent);
    await _flush();

    expect(values, [(workflows: absent, activity: working)]);
  });

  test(
    'an incompatible initial source value fails before publication',
    () async {
      final counts = StreamController<SampleCount>.broadcast();
      addTearDown(counts.close);
      final source = StateSliceSource(
        codec: SampleCount.codec,
        observe: () => counts.stream,
      );
      final snapshots = coordinate_state((inputs) {
        final count = source.retain(inputs);
        return () =>
            RudraState(required_slices: [SampleCount.key], slices: [count()]);
      });

      final result = expectLater(
        snapshots,
        emitsInOrder([emitsError(isA<StateError>()), emitsDone]),
      );
      counts.add(const DerivedCount(4));

      await result;
      expect(counts.hasListener, isFalse);
    },
  );

  test('preserves both domain references across interleaved updates', () async {
    final values = <_Composite>[];
    final subscription = composite.listen(values.add);
    addTearDown(subscription.cancel);

    workflows.add(absent);
    activity.add(idle);
    await _flush();

    activity.add(working);
    await _flush();
    workflows.add(active);
    await _flush();
    activity.add(finished);
    await _flush();

    expect(values, [
      (workflows: absent, activity: idle),
      (workflows: absent, activity: working),
      (workflows: active, activity: working),
      (workflows: active, activity: finished),
    ]);
    expect(values.last.workflows, same(active));
    expect(values.last.workflows.current_workflow?.version, 1);
    expect(values.first.workflows, same(absent));
    expect(values.first.activity.count, 0);
  });

  test(
    'uses the latest activity during replay and discards overtaken workflow',
    () async {
      const owner = 'owner';
      final commits = LocalWorkflowCommitChannel();
      final replay_started = Completer<void>();
      final release_replay = Completer<void>();
      var restoration_count = 0;
      var stored = absent;
      final observer = WorkflowStateObserver(
        read_state: () async {
          final sampled = stored;
          if (++restoration_count == 2) {
            replay_started.complete();
            await release_replay.future;
          }
          return sampled;
        },
        commits: commits,
        os_user_id: owner,
      );
      final values = <_Composite>[];
      final subscription = _compose(
        observer.observe,
        () => activity.stream,
      ).listen(values.add);

      try {
        activity.add(idle);
        await _flush();
        expect(values, [(workflows: absent, activity: idle)]);

        stored = active;
        commits.publish(os_user_id: owner);
        await replay_started.future;

        activity.add(working);
        await _flush();
        expect(values.last, (workflows: absent, activity: working));
        expect(restoration_count, 2);

        final replacement = WorkflowsState(current_workflow: null);
        stored = replacement;
        commits.publish(os_user_id: owner);
        activity.add(finished);
        await _flush();
        release_replay.complete();
        await _flush();

        expect(restoration_count, 3);
        expect(values, [
          (workflows: absent, activity: idle),
          (workflows: absent, activity: working),
          (workflows: absent, activity: finished),
          (workflows: replacement, activity: finished),
        ]);
      } finally {
        if (!release_replay.isCompleted) release_replay.complete();
        await subscription.cancel();
        await commits.close();
      }
    },
  );

  test('source failure before readiness reports the original error', () async {
    final failure = StateError('Initial activity unavailable.');
    final result = expectLater(
      composite,
      emitsInOrder([emitsError(same(failure)), emitsDone]),
    );

    workflows.add(absent);
    activity.addError(failure);
    await result;
    expect(workflows.hasListener, isFalse);
    expect(activity.hasListener, isFalse);
  });

  test('source completion invalidates the available composite', () async {
    final result = expectLater(
      composite,
      emitsInOrder([
        (workflows: absent, activity: idle),
        emitsError(isA<StateError>()),
        emitsDone,
      ]),
    );

    workflows.add(absent);
    activity.add(idle);
    await _flush();

    await activity.close();
    workflows.add(active);
    await result;
    expect(workflows.hasListener, isFalse);
  });

  test(
    'cancellation stops composition and drains both source subscriptions',
    () async {
      final release = Completer<void>();
      final cancelling = Completer<void>();
      final draining_workflows = StreamController<WorkflowsState>(
        onCancel: () {
          cancelling.complete();
          return release.future;
        },
      );

      final values = <_Composite>[];
      final subscription = _compose(
        () => draining_workflows.stream,
        () => activity.stream,
      ).listen(values.add);

      draining_workflows.add(absent);
      activity.add(idle);
      await _flush();

      var stopped = false;
      final disposed = subscription.cancel().then((_) => stopped = true);
      try {
        await cancelling.future;
        activity.add(finished);
        draining_workflows.add(active);
        await _flush();

        expect(activity.hasListener, isFalse);
        expect(stopped, isFalse);
        expect(values, [(workflows: absent, activity: idle)]);
      } finally {
        release.complete();
        await disposed;
        await draining_workflows.close();
      }

      expect(stopped, isTrue);
    },
  );
}

/// A test-only immutable domain value emitted independently of workflows.
final class _Activity {
  /// Stores the number of completed observations in [count].
  const _Activity(this.count);

  /// Completed observations at snapshot time.
  final int count;
}

/// Test composition with explicit selectors for both required domains.
typedef _Composite = ({WorkflowsState workflows, _Activity activity});

/// Coordinates validated snapshots supplied by [workflows] and [activity].
Stream<_Composite> _compose(
  Stream<WorkflowsState> Function() workflows,
  Stream<_Activity> Function() activity,
) => coordinate_state((inputs) {
  final current_workflows = inputs.retain(
    domain: 'workflows',
    observe: workflows,
  );
  final current_activity = inputs.retain(domain: 'activity', observe: activity);
  return () => (workflows: current_workflows(), activity: current_activity());
});

/// Gives queued inputs and composition callbacks a turn.
Future<void> _flush() => Future<void>.delayed(Duration.zero);
