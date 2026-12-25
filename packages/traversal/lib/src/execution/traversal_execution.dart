import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

import '../coverage/traversal_coverage_accumulator.dart';
import '../coverage/traversal_exclusion.dart';
import '../policies/filesystem_boundary_policy.dart';
import '../policies/traversal_policy.dart';
import 'traversal_cancellation.dart';
import 'traversal_candidate.dart';
import 'traversal_checkpoint.dart';
import 'traversal_disposal_exception.dart';
import 'traversal_frame.dart';
import 'traversal_observation_consumer.dart';
import 'traversal_result.dart';

/// Coordinates one scope-guided filesystem traversal execution.
///
/// Owns the established root, active directory frames,
/// cancellation checkpoints and coverage accumulation.
///
/// Traversal is incremental and depth-first. Observations are
/// consumed before further traversal advances.
///
/// Instances belong to one execution only.
///
/// `target` is the TargetTraversal adapter for the bound target.
/// `effective_scope` comes from `TreeShaker.shake()` using that target's path
/// semantics.
///
/// Example:
/// ```dart
/// final execution = TraversalExecution(
///   target: target,
///   scope: effective_scope,
///   policy: TraversalPolicy(),
///   cancellation: TraversalCancellation(),
///   on_observation: (observation) {
///     print(observation.entry?.path.value);
///     // prints: the observed entry’s path or null for an issue
///   },
/// );
///
/// final result = await execution.run(); // returns: TraversalResult
/// ```
final class TraversalExecution {
  /// Creates an inactive traversal execution.
  ///
  /// [target] supplies verified native filesystem resources.
  /// [scope] identifies the effective traversal selection.
  /// [policy] supplies mandatory safeguards and resource limits.
  /// [cancellation] supplies the cooperative cancellation signal.
  /// [events] lends pre-resolved optional publication alongside required processing.
  /// [on_observation] consumes incremental filesystem observations.
  ///
  /// Construction does not acquire native resources.
  TraversalExecution({
    required this.target,
    required this.scope,
    required this.policy,
    required this.cancellation,
    required this.on_observation,
    EventPublishers? events,
  }) : _entries = events?.publisher<FilesystemEntry>(),
       _issues = events?.publisher<InspectionIssue>(),
       _results = events?.publisher<TraversalResult>(),
       _coverage = TraversalCoverageAccumulator(policy.diagnostic_limit),
       _checkpoint = TraversalCheckpoint(
         cancellation: cancellation,
         yield_interval: policy.yield_interval,
       );

  /// Target capability borrowed for this execution.
  final TargetTraversal target;

  /// Immutable effective traversal scope.
  final EffectiveScope scope;

  /// Immutable traversal configuration.
  final TraversalPolicy policy;

  /// Cooperative cancellation signal.
  final TraversalCancellation cancellation;

  /// Incremental observation consumer.
  final TraversalObservationConsumer on_observation;

  final EventPublisher<FilesystemEntry>? _entries;
  final EventPublisher<InspectionIssue>? _issues;
  final EventPublisher<TraversalResult>? _results;

  /// Operation-local coverage accumulation.
  final TraversalCoverageAccumulator _coverage;

  /// Operation-local cancellation and responsiveness coordinator.
  final TraversalCheckpoint _checkpoint;

  /// Active depth-first directory resource stack.
  final List<TraversalFrame> _frames = [];

  /// Retained native resource disposal failures.
  final List<Object> _disposal_failures = [];

  /// Established root owned by this execution.
  TraversalRoot? _root;

  /// Whether the execution has already been invoked.
  bool _started = false;

  /// Executes the effective scope and releases owned resources.
  ///
  /// Returns a completed or successfully cancelled result.
  ///
  /// Invalid root establishment, unexpected execution failures
  /// and observation consumer failures propagate.
  ///
  /// Throws [TraversalDisposalException] when resource release
  /// cannot be confirmed.
  ///
  /// Throws [StateError] when invoked more than once.
  Future<TraversalResult> run() async {
    if (_started) {
      throw StateError('Traversal execution has already started.');
    }

    _started = true;

    Object? execution_error;
    StackTrace? execution_stack;

    try {
      await _establish_root();
      await _visit_root();
      await _traverse();
      await _checkpoint.check();
      await _root!.verify();
      await _checkpoint.check();
    } on TraversalCancelled {
      // Cancellation becomes a terminal result only after
      // every owned resource has been released.
    } catch (error, stack) {
      execution_error = error;
      execution_stack = stack;
    } finally {
      await _dispose_resources();
    }

    if (_disposal_failures.isNotEmpty) {
      throw TraversalDisposalException(
        failures: _disposal_failures,
        execution_error: execution_error,
      );
    }

    if (execution_error != null) {
      Error.throwWithStackTrace(execution_error, execution_stack!);
    }

    final result = _create_result();
    _results?.publish(result);
    return result;
  }

  /// Establishes and validates the requested native root.
  ///
  /// The root remains owned even when subsequent validation
  /// fails, allowing the execution's disposal phase to release it.
  Future<void> _establish_root() async {
    await _checkpoint.check();

    final root = await target.establish_root(
      scope.base,
      directory_budget: policy.resources.max_open_directories,
    );

    _root = root;

    _validate_root(root);

    await _checkpoint.check();
    await root.verify();
    await _checkpoint.check();
  }

  /// Validates the portable guarantees of [root].
  ///
  /// Native adapters must establish a known identity and
  /// consistent directory ownership within the supplied budget.
  void _validate_root(TraversalRoot root) {
    final entry = root.entry;

    if (!scope.path_semantics.is_same_path(entry.path, scope.base)) {
      throw _failure(
        root.entry.path,
        TargetInspectionErrorCode.identityChanged,
        'Established root differs from the requested base.',
        operation: TargetInspectionOperation.establishTraversalRoot,
      );
    }

    if (entry.metadata.identity == null) {
      throw _failure(
        entry.path,
        TargetInspectionErrorCode.identityUnavailable,
        'Base filesystem identity is unavailable.',
        operation: TargetInspectionOperation.establishTraversalRoot,
      );
    }

    final is_directory = entry.kind == FilesystemEntryKind.directory;
    final is_regular_file = entry.kind == FilesystemEntryKind.regularFile;

    if ((!is_directory && !is_regular_file) ||
        (is_directory != (root.directory != null))) {
      throw _failure(
        entry.path,
        TargetInspectionErrorCode.unsupportedRootKind,
        'Root kind or directory resource is invalid.',
        operation: TargetInspectionOperation.establishTraversalRoot,
      );
    }

    if (root.directory_resources < 0 ||
        root.directory_resources > policy.resources.max_open_directories ||
        (is_directory && root.directory_resources == 0)) {
      throw _failure(
        entry.path,
        TargetInspectionErrorCode.resourceBudgetExceeded,
        'Root establishment exceeded its resource budget.',
        operation: TargetInspectionOperation.establishTraversalRoot,
      );
    }

    final directory = root.directory;

    if (directory != null &&
        (directory.entry.kind != FilesystemEntryKind.directory ||
            directory.entry.metadata.identity != entry.metadata.identity ||
            !scope.path_semantics.is_same_path(
              directory.entry.path,
              entry.path,
            ))) {
      throw _failure(
        entry.path,
        TargetInspectionErrorCode.identityChanged,
        'Root directory resource does not match the established entry.',
        operation: TargetInspectionOperation.establishTraversalRoot,
      );
    }
  }

  /// Visits the established base according to its effective selection.
  ///
  /// An explicitly empty scope verifies the base but produces
  /// no entry observations or directory enumeration.
  Future<void> _visit_root() async {
    if (scope.is_empty) {
      return;
    }

    final root = _root!;
    final entry = root.entry;

    await _observe_entry(entry, scope.root);

    if (policy.entries.blocks_selected_descendants(entry, scope.root)) {
      await _record_blocked_descendants(entry);
      return;
    }

    final directory = root.directory;

    if (directory != null && policy.entries.may_descend(entry, scope.root)) {
      _push_frame(directory, scope.root, depth: 0, owns_directory: false);
    }
  }

  /// Advances the active directory stack until traversal ends.
  ///
  /// Every iteration processes one candidate or completes
  /// one directory frame.
  Future<void> _traverse() async {
    while (_frames.isNotEmpty) {
      await _checkpoint.check();

      final frame = _frames.last;
      final candidate = await _next_candidate(frame);

      if (candidate == null) {
        await _complete_frame(frame);
        continue;
      }

      await _visit_candidate(frame, candidate);
    }
  }

  /// Obtains the next candidate from [frame].
  ///
  /// Verifies original declaration spelling before resolving
  /// explicit paths or advancing directory enumeration.
  ///
  /// Native enumeration failures end the affected frame.
  Future<TraversalCandidate?> _next_candidate(TraversalFrame frame) async {
    try {
      await _verify_declarations(frame);

      return await frame.next_candidate();
    } on TargetInspectionException catch (error) {
      await _record_issue(error);
      return null;
    }
  }

  /// Verifies original declaration spelling applicable to [frame].
  ///
  /// Individual declaration verification cooperates with
  /// cancellation even when the scope contains many declarations.
  Future<void> _verify_declarations(TraversalFrame frame) async {
    for (final name in frame.declared_names) {
      await _checkpoint.check();

      await frame.directory.verify_declared_names([name]);
    }

    await _checkpoint.check();
  }

  /// Visits [candidate] under [frame]'s effective selection.
  ///
  /// Unselected entries are ignored before child metadata
  /// inspection or directory acquisition.
  Future<void> _visit_candidate(
    TraversalFrame frame,
    TraversalCandidate candidate,
  ) async {
    if (frame.was_visited_directly(candidate)) {
      return;
    }

    final path = scope.path_semantics.child(
      frame.directory.entry.path,
      candidate.name,
    );

    final branch = frame.branch.child(candidate.name);

    if (!branch.has_inclusion) {
      _record_exclusion(path, TraversalExclusionReason.selection);

      return;
    }

    final entry = await _inspect_candidate(frame, candidate);

    if (entry == null) {
      return;
    }

    // Use the inspected identity to establish the boundary before sending the
    // entry to any consumer or deciding whether to open it as a directory.
    if (!await _accept_boundary(entry)) {
      return;
    }

    await _observe_entry(entry, branch);
    await _descend(frame, candidate, entry, branch);
  }

  /// Inspects a selected immediate child.
  ///
  /// Native inspection failures preserve unaffected branches.
  /// Identity or alias uncertainty ends the affected directory
  /// frame when its verification context is no longer reliable.
  Future<FilesystemEntry?> _inspect_candidate(
    TraversalFrame frame,
    TraversalCandidate candidate,
  ) async {
    await _checkpoint.check();

    try {
      final entry = await frame.directory.inspect_child(candidate.name);

      // Recheck declaration spelling before accepting an
      // observation obtained during a changing namespace.
      await _verify_declarations(frame);

      final expected_path = scope.path_semantics.child(
        frame.directory.entry.path,
        candidate.name,
      );

      if (!scope.path_semantics.is_same_path(entry.path, expected_path)) {
        throw _failure(
          expected_path,
          TargetInspectionErrorCode.identityChanged,
          'Observed entry differs from the requested child.',
        );
      }

      return entry;
    } on TargetInspectionException catch (error) {
      await _handle_branch_failure(frame, error);
      return null;
    }
  }

  /// Evaluates the established filesystem boundary for [entry].
  ///
  /// Foreign filesystems are expected exclusions. Unknown
  /// filesystem identity reduces coverage.
  Future<bool> _accept_boundary(FilesystemEntry entry) async {
    final decision = policy.boundary.evaluate(
      entry: entry,
      base_identity: _root!.entry.metadata.identity!,
    );

    switch (decision) {
      case FilesystemBoundaryDecision.withinBoundary:
        return true;

      case FilesystemBoundaryDecision.foreignFilesystem:
        _record_exclusion(
          entry.path,
          TraversalExclusionReason.filesystemBoundary,
        );
        return false;

      case FilesystemBoundaryDecision.unknownIdentity:
        await _record_issue(
          _failure(
            entry.path,
            TargetInspectionErrorCode.identityUnavailable,
            'Entry filesystem identity is unavailable.',
          ),
        );
        return false;
    }
  }

  /// Produces an observation for a selected [entry].
  ///
  /// [branch] determines whether the entry itself is selected
  /// rather than merely required for descendant access.
  ///
  /// Consumer completion provides traversal backpressure.
  Future<void> _observe_entry(FilesystemEntry entry, ScopeBranch branch) async {
    if (!policy.entries.may_observe(branch)) {
      return;
    }

    await _checkpoint.check();

    _entries?.publish(entry);
    await on_observation(FilesystemObservation.success(entry));

    _coverage.observe();
  }

  /// Acquires a directory resource when descent is permitted.
  ///
  /// The candidate's inspected identity is supplied to the
  /// native adapter for mandatory replacement verification.
  Future<void> _descend(
    TraversalFrame frame,
    TraversalCandidate candidate,
    FilesystemEntry entry,
    ScopeBranch branch,
  ) async {
    if (policy.entries.blocks_selected_descendants(entry, branch)) {
      await _record_blocked_descendants(entry);
      return;
    }

    if (!policy.entries.may_descend(entry, branch)) {
      return;
    }

    await _checkpoint.check();

    final depth = frame.depth + 1;

    if (!policy.resources.may_acquire(
      open_directories: _open_directory_count,
      depth: depth,
    )) {
      await _record_resource_exhaustion(entry);
      return;
    }

    late final TraversalDirectory directory;

    try {
      await _verify_declarations(frame);

      directory = await frame.directory.open_directory(
        candidate.name,
        expected: entry,
      );
    } on TargetInspectionException catch (error) {
      await _handle_branch_failure(frame, error);
      return;
    }

    // Transfer ownership immediately after acquisition.
    // A cancellation checkpoint must not intervene between
    // acquiring the resource and retaining it for disposal.
    try {
      _push_frame(directory, branch, depth: depth, owns_directory: true);
    } catch (_) {
      await _release_directory(directory);
      rethrow;
    }
  }

  /// Counts retained root and descendant directory resources.
  int get _open_directory_count =>
      _root!.directory_resources +
      _frames.where((frame) => frame.owns_directory).length;

  /// Retains a new active directory frame.
  ///
  /// [directory] supplies the established native resource.
  /// [branch] identifies the applicable effective selection.
  /// [depth] identifies its relative traversal depth.
  /// [owns_directory] identifies whether the frame owns disposal.
  void _push_frame(
    TraversalDirectory directory,
    ScopeBranch branch, {
    required int depth,
    required bool owns_directory,
  }) {
    _frames.add(
      TraversalFrame(
        directory: directory,
        branch: branch,
        depth: depth,
        owns_directory: owns_directory,
        declared_names: scope.declared_names_for(directory.entry.path),
      ),
    );
  }

  /// Records an unreachable explicitly selected descendant.
  Future<void> _record_blocked_descendants(FilesystemEntry entry) {
    return _record_issue(
      _failure(
        entry.path,
        TargetInspectionErrorCode.notDirectory,
        'Selected descendants cannot be reached through this entry.',
      ),
    );
  }

  /// Records an incomplete branch caused by resource exhaustion.
  Future<void> _record_resource_exhaustion(FilesystemEntry entry) {
    return _record_issue(
      _failure(
        entry.path,
        TargetInspectionErrorCode.resourceBudgetExceeded,
        'Directory traversal would exceed the resource budget.',
        operation: TargetInspectionOperation.openTraversalDirectory,
      ),
    );
  }

  /// Handles an inspection failure affecting [frame].
  ///
  /// Verification failures invalidate the current directory
  /// context rather than permitting further child access.
  Future<void> _handle_branch_failure(
    TraversalFrame frame,
    TargetInspectionException error,
  ) async {
    await _record_issue(error);

    if (error.operation == TargetInspectionOperation.verifyTraversal) {
      await _remove_frame(frame);
    }
  }

  /// Records and emits a typed inspection issue.
  ///
  /// Native resource disposal failures are fatal and must not
  /// be converted into ordinary partial coverage.
  Future<void> _record_issue(TargetInspectionException error) async {
    if (error.code == TargetInspectionErrorCode.resourceDisposalFailed) {
      throw error;
    }

    await _checkpoint.check();

    final issue = InspectionIssue.from_target_exception(error);

    _coverage.issue(issue);

    _issues?.publish(issue);
    await on_observation(FilesystemObservation.failure(issue));
  }

  /// Records an expected exclusion at [path].
  void _record_exclusion(TargetPath path, TraversalExclusionReason reason) {
    _coverage.exclude(TraversalExclusion(path: path, reason: reason));
  }

  /// Completes [frame] and releases its owned resource.
  ///
  /// Direct-only visits are not counted as completed directory
  /// enumerations.
  Future<void> _complete_frame(TraversalFrame frame) async {
    if (frame.enumeration_finished) {
      _coverage.complete_directory();
    }

    await _remove_frame(frame);
  }

  /// Removes the innermost active frame.
  ///
  /// A disposal failure stops further traversal. Remaining
  /// resources are released by the execution's disposal phase.
  Future<void> _remove_frame(TraversalFrame frame) async {
    if (!identical(_frames.last, frame)) {
      throw StateError('Traversal frame ownership order is invalid.');
    }

    _frames.removeLast();

    if (frame.owns_directory) {
      final released = await _release_directory(frame.directory);

      if (!released) {
        throw StateError('Directory resource release failed.');
      }
    }
  }

  /// Attempts to release [directory].
  ///
  /// Returns whether disposal was confirmed and retains any
  /// failure for the terminal disposal outcome.
  Future<bool> _release_directory(TraversalDirectory directory) async {
    try {
      await directory.dispose();
      return true;
    } catch (error) {
      _disposal_failures.add(error);
      return false;
    }
  }

  /// Releases all remaining resources in dependency order.
  ///
  /// Every release is attempted even when another release fails.
  /// The borrowed root directory is released by its root owner.
  Future<void> _dispose_resources() async {
    while (_frames.isNotEmpty) {
      final frame = _frames.removeLast();

      if (frame.owns_directory) {
        await _release_directory(frame.directory);
      }
    }

    final root = _root;

    if (root != null) {
      try {
        await root.dispose();
      } catch (error) {
        _disposal_failures.add(error);
      }
    }
  }

  /// Constructs the terminal result after successful disposal.
  TraversalResult _create_result() {
    final cancelled = cancellation.is_requested;

    return TraversalResult(
      status: cancelled ? TraversalStatus.cancelled : TraversalStatus.completed,
      scope: scope,
      policy: policy,
      established_base: _root?.established_path,
      base_identity: _root?.entry.metadata.identity,
      coverage: _coverage.snapshot(finished: !cancelled),
    );
  }

  /// Constructs a portable traversal inspection failure.
  ///
  /// [path], [code] and [message] describe the failed operation.
  /// [operation] defaults to individual entry inspection.
  TargetInspectionException _failure(
    TargetPath path,
    TargetInspectionErrorCode code,
    String message, {
    TargetInspectionOperation operation = TargetInspectionOperation.inspect,
  }) {
    return TargetInspectionException(
      code: code,
      operation: operation,
      path: path,
      message: message,
    );
  }
}
