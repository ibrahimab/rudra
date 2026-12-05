/// Stable categories of event submission failure.
///
/// These failures concern accepting a request, not the eventual
/// result of workflow processing.
///
/// Example
///
/// A durable storage failure is distinguishable from an accepted command whose
/// processing later yields a business rejection.
enum EventSubmissionErrorCode {
  /// The request could not be committed to durable storage.
  persistence_failed,

  /// An idempotency key conflicts with a different submission.
  idempotency_conflict,
}

/// Indicates that durable event submission was unsuccessful.
///
/// No successful submission acknowledgment may be returned
/// when this exception is thrown.
///
/// Business-level rejection belongs to subsequent processing.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// void main() {
///   throw EventSubmissionException(
///     code: EventSubmissionErrorCode.persistence_failed,
///     message: 'Unable to persist the submitted event.',
///   ); // throws: EventSubmissionException
/// }
/// ```
final class EventSubmissionException implements Exception {
  /// Creates a typed submission failure.
  const EventSubmissionException({required this.code, required this.message});

  /// Stable failure classification.
  final EventSubmissionErrorCode code;

  /// Human-readable diagnostic explanation.
  final String message;

  /// Formats the stable submission failure and its diagnostic details.
  @override
  String toString() {
    return 'EventSubmissionException('
        'code: ${code.name}): $message';
  }
}
