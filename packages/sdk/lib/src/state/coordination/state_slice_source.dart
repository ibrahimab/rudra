import 'package:rudra_events/rudra_state.dart';

import '../messaging/serialization/state_slice_codec.dart';
import 'coordinate_state.dart';

/// Associates a feature's typed authoritative source and codec at the host.
///
/// The feature owns validation, restoration and ordering. The host owns the
/// resources used by the source and composes it for one authenticated owner.
///
/// Example:
/// ```dart
/// final source = ProgressSource();
/// try {
///   final contribution = StateSliceSource(
///     codec: const ProgressStateCodec().slice_codec,
///     observe: source.observe,
///   );
///   assert(contribution.codec.key == ProgressState.key);
/// } finally {
///   await source.close();
/// }
/// ```
final class StateSliceSource<T extends StateSlice> {
  /// Pairs [codec] with the authoritative [observe] factory.
  ///
  /// Each subscription must begin with a validated value and remain open
  /// for the observation lifetime. Construction does not start the source.
  const StateSliceSource({
    required this.codec,
    required Stream<T> Function() observe,
  }) : _observe = observe;

  /// Feature-owned serialization for the values emitted by this source.
  final StateSliceCodec<T> codec;

  /// Creates the authoritative stream for one coordination subscription.
  final Stream<T> Function() _observe;

  /// Binds the source to [inputs] and returns its latest-value selector.
  ///
  /// Each source value is checked against the exact slice type before the
  /// coordinator accepts it. Source and validation errors propagate through
  /// coordination. The returned selector throws [StateError] before the first
  /// accepted value. Calling this method after [inputs] has finished binding
  /// throws [StateError].
  StateSliceBinding<T> Function() retain(StateInputs inputs) => inputs.retain(
    domain: codec.key.id,
    observe: () => _observe().map(
      (value) => StateSliceBinding<T>(key: codec.key, value: value),
    ),
  );
}
