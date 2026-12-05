import 'validation_issue.dart';

/// Defines an independently executable validation capability.
///
/// Implementations evaluate their supplied value without mutating it.
///
/// Violated invariants are returned as validation issues. Unexpected
/// execution failures must propagate rather than being represented
/// as ordinary validation diagnostics.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// final class PositiveIntegerValidator implements Validator<int> {
///   @override
///   Iterable<ValidationIssue> validate(int value) sync* {
///     if (value <= 0) {
///       yield const ValidationIssue(
///         code: 'integer.not_positive',
///         message: 'The value must be positive.',
///       );
///     }
///   }
/// }
///
/// void main() {
///   final validator = PositiveIntegerValidator(); // returns: PositiveIntegerValidator
///   assert(validator.validate(1).isEmpty); // expected: true
///   assert(validator.validate(0).length == 1); // expected: true
/// }
/// ```
abstract interface class Validator<T> {
  /// Evaluates [value] against this validator's invariants.
  ///
  /// Returns zero or more structured validation issues.
  ///
  /// Implementations must not assume another validator has already
  /// established the validity of the supplied value.
  Iterable<ValidationIssue> validate(T value);
}
