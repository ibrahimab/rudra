import 'package:rudra_sdk/rudra_sdk.dart';

/// Test-only domain that owns a nonnegative count.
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
final class DerivedCount extends SampleCount {
  /// Creates a subtype of the registered concrete count.
  const DerivedCount(super.value);
}

/// Test-only domain that owns a nullable selection.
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
