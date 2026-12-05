/// Describes one violated validation invariant.
///
/// Validation issues are structured domain diagnostics, not exceptions
/// or presentation instructions.
///
/// Stable codes allow future consumers to associate issues with localized
/// descriptions or remediation guidance without parsing message text.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   final issue = ValidationIssue(
///     code: 'scan.invalid_limit',
///     field: 'limit',
///     message: 'The candidate limit must be positive.',
///   ); // returns: ValidationIssue
///
///   print(issue.field); // prints: limit
/// }
/// ```
final class ValidationIssue {
  /// Creates an immutable validation diagnostic.
  ///
  /// [code] identifies the violated invariant.
  /// [field] optionally identifies the affected property.
  /// [message] provides a human-readable explanation.
  const ValidationIssue({
    required this.code,
    this.field,
    required this.message,
  });

  /// Stable identifier of the violated invariant.
  final String code;

  /// Affected property, when the issue belongs to a specific field.
  ///
  /// Null represents an issue concerning the value as a whole.
  final String? field;

  /// Human-readable diagnostic explaining the violated invariant.
  final String message;
}
