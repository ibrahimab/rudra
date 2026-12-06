import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';

/// Reports an ownership failure accompanied by a failed release.
///
/// Nested failures retain earlier operation and disposal evidence when
/// several acquired ownership scopes fail to release.
///
/// `lease` is the acquired HostOwnershipLease. The caller supplies
/// `validate_acquired_ownership` to check the resources protected by that
/// lease.
///
/// Example:
/// ```dart
/// try {
///   await run_with_ownership_rollback(lease, validate_acquired_ownership);
/// } on OwnershipDisposalException catch (error) {
///   print(error.operation_error); // prints: the operation error retained by the exception
///   print(error.disposal_error);
///   // prints: the lease disposal error retained by the exception
///   rethrow;
/// }
/// ```
base class OwnershipDisposalException implements Exception {
  /// Preserves the original error objects and stack traces.
  const OwnershipDisposalException({
    required this.operation_error,
    required this.operation_stack,
    required this.disposal_error,
    required this.disposal_stack,
  });

  /// Original acquisition, validation or execution failure.
  final Object operation_error;

  /// Stack trace of the original failure.
  final StackTrace operation_stack;

  /// Error from releasing the already acquired ownership.
  final Object disposal_error;

  /// Stack trace from the failed release.
  final StackTrace disposal_stack;

  /// Describes both failures. The original stack traces are available
  /// through [operation_stack] and [disposal_stack].
  @override
  String toString() =>
      'Ownership operation failed: $operation_error\n'
      'Ownership disposal also failed: $disposal_error';
}

/// Runs [operation] while the caller retains [lease].
///
/// On success, the caller keeps the lease. On failure, this releases the
/// lease once and rethrows the original error with its stack. If release also
/// fails, [disposal_failure] preserves both errors and their stacks.
///
/// The returned lease belongs to the caller. Supply acquisition for an
/// independent ownership boundary and validation for the exact resource
/// acquired.
///
/// `acquire_lease` creates the HostOwnershipLease for the intended resource,
/// and `validate_acquired_ownership` checks that resource. The caller owns
/// the returned lease.
///
/// Example:
/// ```dart
/// final lease = await acquire_lease(); // returns: HostOwnershipLease
/// final validated_lease = run_with_ownership_rollback(lease, () async {
///   await validate_acquired_ownership();
///   return lease;
/// });
/// ```
Future<T> run_with_ownership_rollback<T>(
  HostOwnershipLease lease,
  FutureOr<T> Function() operation, {
  OwnershipDisposalException Function({
        required Object operation_error,
        required StackTrace operation_stack,
        required Object disposal_error,
        required StackTrace disposal_stack,
      })
      disposal_failure =
      OwnershipDisposalException.new,
}) async {
  try {
    return await operation();
  } catch (operation_error, operation_stack) {
    try {
      await lease.release();
    } catch (disposal_error, disposal_stack) {
      throw disposal_failure(
        operation_error: operation_error,
        operation_stack: operation_stack,
        disposal_error: disposal_error,
        disposal_stack: disposal_stack,
      );
    }
    // A successful release leaves the original failure and stack intact.
    rethrow;
  }
}
