import 'slices/state_slice.dart';

/// Immutable composite application state exposed by Rudra's SDK.
///
/// Each required slice retains its independently owned, validated value.
/// Domain values can refer to different points in time. Composition has no
/// transaction across their independently owned evidence.
///
/// Construction validates slice coverage and types. Authority comes from the
/// domain sources that supply values and the host that coordinates them.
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
///   assert(state.telemetry.execution == null); // expected: true
/// }
/// ```
final class RudraState {
  /// Constructs a snapshot from [slices] for explicitly [required_slices].
  ///
  /// Copies the associations and retains each immutable domain value.
  /// Throws [StateError] for an empty required set, duplicate identifiers or
  /// types, unexpected contributions, missing contributions or conflicting
  /// key types. The resulting bindings are ordered by identifier.
  factory RudraState({
    required Iterable<StateSliceKey<StateSlice>> required_slices,
    required Iterable<StateSliceBinding<StateSlice>> slices,
  }) {
    final required = <String, StateSliceKey<StateSlice>>{};
    final types = <Type>{};

    for (final key in required_slices) {
      if (required.containsKey(key.id)) {
        throw StateError(
          'Duplicate application state slice identifier: ${key.id}.',
        );
      }
      if (!types.add(key.slice_type)) {
        throw StateError(
          'Duplicate application state slice type: ${key.slice_type}.',
        );
      }
      required[key.id] = key;
    }

    if (required.isEmpty) {
      throw StateError('Application state requires at least one slice.');
    }

    final bindings = <String, StateSliceBinding<StateSlice>>{};
    for (final binding in slices) {
      final id = binding.key.id;
      final key = required[id];
      if (key == null) {
        throw StateError('Unsupported application state slice: $id.');
      }
      if (key != binding.key) {
        throw StateError(
          'Application state slice $id requires ${key.slice_type}.',
        );
      }
      if (bindings.containsKey(id)) {
        throw StateError(
          'Duplicate application state slice contribution: $id.',
        );
      }

      // Each binding already checked the value against its exact key type.
      bindings[id] = binding;
    }

    final ids = required.keys.toList()..sort();
    return RudraState._(
      Map.unmodifiable({
        for (final id in ids)
          id:
              bindings[id] ??
              (throw StateError('Missing application state slice: $id.')),
      }),
    );
  }

  /// Retains the validated, immutable binding index.
  RudraState._(this._bindings);

  /// Domain identities and values ordered by stable identifier.
  final Map<String, StateSliceBinding<StateSlice>> _bindings;

  /// Returns the validated bindings in stable identifier order.
  Iterable<StateSliceBinding<StateSlice>> get slice_bindings =>
      _bindings.values;

  /// Returns the concrete state for [key], or null if it is absent.
  ///
  /// Throws [StateError] if the identifier is present with a conflicting
  /// declared type. An established empty domain still has a non-null value.
  T? slice<T extends StateSlice>(StateSliceKey<T> key) {
    final binding = _bindings[key.id];
    if (binding == null) return null;

    if (binding.key != key) {
      throw StateError(
        'Application state slice ${key.id} has type ${binding.key.slice_type}, '
        'requested ${key.slice_type}.',
      );
    }

    return key.require_type(binding.value);
  }

  /// Returns the concrete state for a required [key].
  ///
  /// Throws [StateError] if the contribution is absent or has a conflicting type.
  T require_slice<T extends StateSlice>(StateSliceKey<T> key) =>
      slice(key) ??
      (throw StateError('Missing application state slice: ${key.id}.'));
}
