import 'validation_result.dart';
import 'validation_issue.dart';

/// Represents unsuccessful validation at a mandatory validation boundary.
///
/// Retains all collected issues rather than only the first failure.
///
/// Extends [ArgumentError] so existing argument-validation consumers
/// can continue handling invalid domain construction through their
/// established error contracts.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final result = ValidationResult([
///     const ValidationIssue(
///       code: 'scan.invalid_limit',
///       field: 'limit',
///       message: 'The candidate limit must be positive.',
///     ),
///   ]); // returns: ValidationResult
///
///   final exception = ValidationException(result); // returns: ValidationException
///
///   print(exception.issues.single.code); // prints: scan.invalid_limit
/// }
/// ```
final class ValidationException extends ArgumentError {
  /// Creates an exception carrying the invalid [result].
  ///
  /// Throws [ArgumentError] when the supplied result is valid.
  ValidationException(this.result)
    : super(result.issues.map((issue) => issue.message).join('; ')) {
    // Successful validation must never be represented as a failure.
    if (result.is_valid) {
      throw ArgumentError('Validation exception requires an invalid result.');
    }
  }

  /// Complete immutable validation result.
  final ValidationResult result;

  /// Individual structured validation failures.
  List<ValidationIssue> get issues => result.issues;
}
