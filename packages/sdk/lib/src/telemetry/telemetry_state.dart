import '../state/rudra_state.dart';
import '../state/slices/state_slice.dart';

import 'sampling/execution_telemetry_snapshot.dart';

/// Immutable state of an established execution telemetry domain.
///
/// The domain may contain an active execution, a retained terminal execution,
/// or explicitly established absence of an execution.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final source = TelemetrySource(monotonic_now: () => Duration.zero);
///   // returns: TelemetrySource
///   try {
///     final state = RudraState(
///       required_slices: [TelemetryState.key],
///       slices: [
///         StateSliceBinding(key: TelemetryState.key, value: source.current),
///       ],
///     ); // returns: RudraState
///     assert(state.telemetry.execution == null); // expected: true
///   } finally {
///     await source.close();
///   }
/// }
/// ```
final class TelemetryState extends StateSlice {
  /// Stable application-state identity owned by the telemetry feature.
  static final key = StateSliceKey<TelemetryState>(
    'rudra.application.telemetry',
  );

  /// Creates established telemetry state containing [execution].
  ///
  /// Null represents an available domain without a retained execution.
  /// It does not represent unavailable authoritative observation.
  const TelemetryState({required this.execution});

  /// Current or retained terminal execution measurements.
  final ExecutionTelemetrySnapshot? execution;

  /// Whether this domain currently contains an active execution.
  bool get is_active => execution?.is_active ?? false;
}

/// Feature-owned typed telemetry selectors for composite application state.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   const telemetry = TelemetryState(execution: null); // returns: TelemetryState
///   final state = RudraState(
///     required_slices: [TelemetryState.key],
///     slices: [StateSliceBinding(key: TelemetryState.key, value: telemetry)],
///   ); // returns: RudraState
///
///   assert(state.telemetry.execution == null); // expected: true
/// }
/// ```
extension TelemetryStateAccess on RudraState {
  /// Returns the required telemetry contribution.
  ///
  /// Throws [StateError] when this application-state composition does not
  /// contain the telemetry domain.
  TelemetryState get telemetry => require_slice(TelemetryState.key);
}
