import 'package:rudra_sdk/rudra_sdk.dart';

/// Test-only domain that owns a nonnegative count.
///
/// The count fixture decodes its feature-owned integer payload.
///
/// Example:
/// ```dart
/// final count = SampleCount.codec.decode_binding(3).value; // returns: SampleCount
/// assert(count.value == 3);
/// ```
base class SampleCount extends StateSlice {
  /// Stores the independently observed [value].
  const SampleCount(this.value);

  /// Stable identity of the count domain.
  static final key = StateSliceKey<SampleCount>('test.application.count');

  /// Feature-owned scalar representation and validation.
  static final codec = StateSliceCodec(
    key: key,
    encode: (value) => value.value,
    decode: (payload) {
      if (payload is! int || payload < 0) {
        throw const FormatException('Expected a nonnegative count.');
      }
      return SampleCount(payload);
    },
  );

  /// Current count.
  final int value;
}

/// A subtype used to exercise exact-type validation at erased boundaries.
///
/// The subtype exercises rejection at the state slice key's exact-type
/// boundary.
///
/// Example:
/// ```dart
/// SampleCount.key.require_type(const DerivedCount(3)); // throws: StateError
/// ```
final class DerivedCount extends SampleCount {
  /// Creates a subtype of the registered concrete count.
  const DerivedCount(super.value);
}

/// Test-only domain that owns a nullable selection.
///
/// A null payload decodes to an established empty selection.
///
/// Example:
/// ```dart
/// final selection = SampleSelection.codec.decode_binding(null).value;
/// // returns: SampleSelection
/// assert(selection.value == null);
/// ```
final class SampleSelection extends StateSlice {
  /// Stores the established [value], including an explicit empty selection.
  const SampleSelection(this.value);

  /// Stable identity of the selection domain.
  static final key = StateSliceKey<SampleSelection>(
    'test.application.selection',
  );

  /// Accepts an explicit empty selection or a nonempty string.
  static final codec = StateSliceCodec(
    key: key,
    encode: (value) => value.value,
    decode: (payload) {
      if (payload == null) return const SampleSelection(null);
      if (payload is! String || payload.isEmpty) {
        throw const FormatException('Expected an established selection.');
      }
      return SampleSelection(payload);
    },
  );

  /// Established selection or null when the domain has no selection.
  final String? value;
}
