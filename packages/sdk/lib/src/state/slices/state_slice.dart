/// Immutable state contributed by an independently owned application domain.
///
/// Implementations must expose only immutable values and collections. The
/// owning feature establishes authority before contributing its state.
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
///   assert(state.slice(TelemetryState.key) == telemetry); // expected: true
/// }
/// ```
abstract base class StateSlice {
  /// Constructs a domain state value.
  const StateSlice();
}

/// Stable, namespaced identity for application state of the exact type [T].
///
/// A key can be shared across host and SDK composition. Keys compare by
/// identifier and declared type. Composition rejects collisions by either.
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
///   assert(state.slice(TelemetryState.key) == telemetry); // expected: true
/// }
/// ```
final class StateSliceKey<T extends StateSlice> {
  /// Creates a key from the feature-owned, dot-separated [id].
  ///
  /// Throws [ArgumentError] for an unqualified identifier or the base
  /// [StateSlice] type. Concrete value types are checked at the binding boundary.
  StateSliceKey(this.id) {
    if (!_namespaced.hasMatch(id)) {
      throw ArgumentError.value(
        id,
        'id',
        'Expected a namespaced slice identifier.',
      );
    }

    if (T == StateSlice) {
      throw ArgumentError(
        'Application state slice $id requires a concrete type.',
      );
    }
  }

  /// Matches identifiers composed of at least two nonempty segments.
  static final _namespaced = RegExp(r'^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)+$');

  /// Stable identifier owned by the contributing feature.
  final String id;

  /// Exact type declared by this key, including after widening its type.
  Type get slice_type => T;

  /// Returns [value] with its declared type.
  ///
  /// Throws [StateError] if the value has a different concrete type,
  /// including a subtype of [T].
  T require_type(StateSlice value) {
    if (value is! T || value.runtimeType != T) {
      throw StateError(
        'Application state slice $id requires $T, received ${value.runtimeType}.',
      );
    }

    return value;
  }

  /// Compares the stable identifier and declared type with [other].
  @override
  bool operator ==(Object other) =>
      other is StateSliceKey<StateSlice> &&
      other.id == id &&
      other.slice_type == slice_type;

  /// Hashes the same identifier and type used for equality.
  @override
  int get hashCode => Object.hash(id, slice_type);
}

/// Associates a typed application-state [key] with its immutable [value].
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   const telemetry = TelemetryState(execution: null); // returns: TelemetryState
///   final binding = StateSliceBinding(key: TelemetryState.key, value: telemetry);
///   // returns: StateSliceBinding<TelemetryState>
///   assert(binding.value is TelemetryState); // expected: true
/// }
/// ```
final class StateSliceBinding<T extends StateSlice> {
  /// Binds [key] to [value] after validating their exact concrete types.
  ///
  /// Throws [StateError] for an incompatible value, including when a caller
  /// has widened a key or value to a shared base type.
  StateSliceBinding({required this.key, required this.value}) {
    key.require_type(value);
  }

  /// Feature-owned identity of this contribution.
  final StateSliceKey<T> key;

  /// Immutable state retained by reference.
  final T value;
}
