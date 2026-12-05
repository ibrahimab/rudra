import '../messaging/serialization/state_slice_codec.dart';
import '../slices/state_slice.dart';
import 'coordinate_state.dart';

/// Associates a feature's typed authoritative source and codec at the host.
///
/// The feature owns validation, restoration and ordering. The host owns the
/// resources used by the source and composes it for one authenticated owner.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final source = TelemetrySource(); // returns: TelemetrySource
///   try {
///     final contribution = StateSliceSource(
///       codec: const TelemetryStateCodec().slice_codec,
///       observe: source.observe,
///     ); // returns: StateSliceSource<TelemetryState>
///     print(contribution.codec.key); // prints: Instance of 'StateSliceKey<TelemetryState>'
///   } finally {
///     await source.close();
///   }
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
