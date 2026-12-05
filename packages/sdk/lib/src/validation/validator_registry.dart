import 'validation_exception.dart';
import 'validation_issue.dart';
import 'validation_result.dart';
import 'validator.dart';

/// Executes an explicitly composed collection of independent validators.
///
/// Registration order determines validation and diagnostic ordering.
/// The registry does not stop at the first violated invariant.
///
/// Registration is immutable after construction. Validators remain
/// independently reusable and are borrowed rather than owned.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// final class PositiveValidator implements Validator<int> {
///   @override
///   Iterable<ValidationIssue> validate(int value) sync* {
///     if (value <= 0) {
///       yield const ValidationIssue(
///         code: 'integer.not_positive',
///         message: 'Expected a positive integer.',
///       );
///     }
///   }
/// }
///
/// void main() {
///   final registry = ValidatorRegistry<int>([PositiveValidator()]);
///   // returns: ValidatorRegistry<int>
///
///   final result = registry.evaluate(0); // returns: ValidationResult
///   assert(result.is_invalid); // expected: true
///
///   registry.require_valid(1);
/// }
/// ```
final class ValidatorRegistry<T> implements Validator<T> {
  /// Creates an immutable registry from [validators].
  ///
  /// Validators are defensively copied in registration order.
  /// An empty registry represents an unrestricted composition.
  ValidatorRegistry(Iterable<Validator<T>> validators)
    : validators = List<Validator<T>>.unmodifiable(validators);

  /// Registered validators in deterministic execution order.
  final List<Validator<T>> validators;

  /// Returns a lazy sequence of diagnostics in registration order.
  ///
  /// [value] is supplied independently to each validator. Iteration runs the
  /// validators and propagates unexpected exceptions unchanged. A consumer that
  /// stops iterating early may leave subsequent validators unexecuted. Use
  /// [evaluate] or [require_valid] when every validator must run before return.
  @override
  Iterable<ValidationIssue> validate(T value) sync* {
    for (final validator in validators) {
      yield* validator.validate(value);
    }
  }

  /// Evaluates [value] and returns its immutable aggregate result.
  ///
  /// Materializes all validation issues before returning.
  ValidationResult evaluate(T value) {
    return ValidationResult(validate(value));
  }

  /// Requires [value] to satisfy every registered validator.
  ///
  /// Throws [ValidationException] containing the complete invalid result.
  /// Unexpected validator execution failures propagate unchanged.
  void require_valid(T value) {
    final result = evaluate(value);

    // Evaluate every validator before deciding whether construction
    // or another mandatory validation boundary must reject the value.
    if (result.is_invalid) {
      throw ValidationException(result);
    }
  }
}
