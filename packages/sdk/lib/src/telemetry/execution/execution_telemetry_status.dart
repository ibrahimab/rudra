/// Observable activity and terminal outcomes of an individual execution.
///
/// These values describe execution, not filesystem coverage or analytical
/// completeness.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   assert(!ExecutionTelemetryStatus.active.is_terminal); // expected: true
///   assert(ExecutionTelemetryStatus.cancelled.is_terminal); // expected: true
/// }
/// ```
enum ExecutionTelemetryStatus {
  /// Execution remains active, including periods without observations.
  active,

  /// The execution owner confirmed successful execution and finalization.
  completed,

  /// The execution owner confirmed cancellation and resource release.
  cancelled,

  /// The execution owner established an execution failure.
  failed;

  /// Whether this status represents a terminal execution outcome.
  bool get is_terminal => this != active;
}
