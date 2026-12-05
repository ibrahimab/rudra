import '../rudra_state.dart';

/// One verified application-state publication within a generation.
///
/// Publication metadata establishes delivery ordering independently
/// of domain workflow identities, versions and journal sequences.
///
/// Example:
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
///   final snapshot = StatePublicationSnapshot(
///     generation: 'fixture-generation',
///     revision: 1,
///     state: state,
///   ); // returns: StatePublicationSnapshot
///
///   assert(snapshot.revision == 1); // expected: true
/// }
/// ```
final class StatePublicationSnapshot {
  /// Associates verified [state] with its publication position.
  ///
  /// [generation] identifies the originating publication lifecycle.
  /// [revision] is its positive, monotonically increasing ordinal.
  ///
  /// Throws [ArgumentError] for a blank generation or non-positive
  /// revision.
  StatePublicationSnapshot({
    required this.generation,
    required this.revision,
    required this.state,
  }) {
    if (generation.trim().isEmpty) {
      throw ArgumentError.value(generation, 'generation');
    }

    if (revision <= 0) {
      throw ArgumentError.value(revision, 'revision');
    }
  }

  /// Opaque identity of the originating publication lifecycle.
  final String generation;

  /// Ordered publication position within [generation].
  ///
  /// Revisions are transient and cannot be compared across generations.
  final int revision;

  /// Immutable application state obtained through authoritative observation.
  final RudraState state;
}
