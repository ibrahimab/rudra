import 'package:rudra_events/rudra_state.dart';

import 'sampling/execution_progress_snapshot.dart';

/// Immutable state of an established execution progress domain.
///
/// The domain may contain an active execution, a retained terminal execution,
/// or explicitly established absence of an execution.
///
/// Example:
/// ```dart
/// final source = ProgressSource(monotonic_now: () => Duration.zero);
/// try {
///   final state = RudraState(
///     required_slices: [ProgressState.key],
///     slices: [
///       StateSliceBinding(key: ProgressState.key, value: source.current),
///     ],
///   );
///   assert(state.progress.execution == null);
/// } finally {
///   await source.close();
/// }
/// ```
final class ProgressState extends StateSlice {
  /// Stable application-state identity owned by the progress feature.
  static final key = StateSliceKey<ProgressState>(
    'rudra.application.telemetry',
  );

  /// Creates established progress state containing [execution].
  ///
  /// Null represents an available domain without a retained execution.
  /// It does not represent unavailable authoritative observation.
  const ProgressState({required this.execution});

  /// Current or retained terminal execution measurements.
  final ExecutionProgressSnapshot? execution;

  /// Whether this domain currently contains an active execution.
  bool get is_active => execution?.is_active ?? false;
}
