import 'validation_issue.dart';

/// Immutable aggregate of validation diagnostics.
///
/// An empty issue collection represents successful validation.
/// A nonempty collection represents one or more violated invariants.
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
///   assert(!result.is_valid); // expected: true
///   assert(result.issues.length == 1); // expected: true
/// }
/// ```
final class ValidationResult {
  /// Creates a result from the supplied [issues].
  ///
  /// The collection is defensively copied and retained immutably
  /// in validation order.
  ValidationResult(Iterable<ValidationIssue> issues)
    : issues = List<ValidationIssue>.unmodifiable(issues);

  /// All validation issues in their original collection order.
  final List<ValidationIssue> issues;

  /// Whether validation completed without any violated invariants.
  bool get is_valid => issues.isEmpty;

  /// Whether validation identified one or more violated invariants.
  bool get is_invalid => issues.isNotEmpty;
}
