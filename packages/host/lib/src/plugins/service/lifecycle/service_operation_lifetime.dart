import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../ownership/ownership_rollback.dart';

/// Acquires ownership for an explicit service operation lifetime.
///
/// The returned lease belongs to the consuming lifetime wrapper.
///
/// Example
///
/// Compose machine coordination before user service ownership. The lifetime
/// releases the acquired leases in reverse order when the operation settles.
typedef ServiceOwnershipAcquisition = Future<HostOwnershipLease> Function();

/// Reports an operation failure accompanied by a disposal failure.
///
/// Preserves both failures and their original stack traces.
///
/// A disposal failure must not silently replace the primary
/// native operation failure.
///
/// Supply the configured service operation lifetime and the operation it must
/// protect.
///
/// ```dart
/// import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
///
/// Future<void> main() async {
///   Future<void> report_service_failure(
///     ServiceOperationLifetime lifetime,
///     Future<void> Function() execute_service_operation,
///   ) async {
///     try {
///       await lifetime.run(execute_service_operation);
///     } on ServiceOperationDisposalException catch (error) {
///       print(error.operation_error); // prints: the service operation error
///       print(error.disposal_error); // prints: the service ownership disposal error
///       rethrow;
///     }
///   }
/// }
/// ```
final class ServiceOperationDisposalException
    extends OwnershipDisposalException {
  /// Creates a combined failure from operation and disposal evidence.
  ///
  /// [operation_error] and [operation_stack] describe the earlier failure.
  /// [disposal_error] and [disposal_stack] describe this scope's release.
  const ServiceOperationDisposalException({
    required super.operation_error,
    required super.operation_stack,
    required super.disposal_error,
    required super.disposal_stack,
  });

  /// Returns a diagnostic description retaining both failures.
  @override
  String toString() =>
      'Service operation failed: $operation_error\n'
      'Ownership disposal also failed: $disposal_error';
}

/// Retains ordered ownership scopes around an entire service operation.
///
/// Acquires each supplied ownership resource in declaration order
/// and releases acquired resources in reverse order.
///
/// Previously acquired resources are released when later acquisition
/// or operation execution fails.
///
/// Construction performs no resource acquisition.
///
/// Compose the machine coordination acquisition first so the service lease is
/// released before machine coordination.
///
/// ```dart
/// import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   Future<void> run_service_operation(
///     Future<HostOwnershipLease> Function() acquire_machine_coordination,
///     Future<HostOwnershipLease> Function() acquire_service_ownership,
///     Future<void> Function() execute_service_operation,
///   ) async {
///     final lifetime = ServiceOperationLifetime([
///       acquire_machine_coordination,
///       acquire_service_ownership,
///     ]); // returns: ServiceOperationLifetime
///
///     await lifetime.run(execute_service_operation);
///   }
/// }
/// ```
final class ServiceOperationLifetime {
  /// Creates a lifetime using the ordered [acquisitions].
  ///
  /// Captures an immutable acquisition sequence.
  ServiceOperationLifetime(Iterable<ServiceOwnershipAcquisition> acquisitions)
    : _acquisitions = List<ServiceOwnershipAcquisition>.unmodifiable(
        acquisitions,
      );

  /// Ownership acquisitions in their required acquisition order.
  final List<ServiceOwnershipAcquisition> _acquisitions;

  /// Executes [operation] within every configured ownership scope.
  ///
  /// Returns the result after successful ownership disposal.
  ///
  /// Acquisition, operation and disposal failures propagate.
  Future<T> run<T>(Future<T> Function() operation) => _run_at(0, operation);

  /// Executes [operation] within the ownership scope at [index].
  ///
  /// Each invocation owns exactly one acquired resource and delegates
  /// subsequent acquisition to the next invocation.
  ///
  /// Once every configured resource has been acquired, executes
  /// the requested operation.
  ///
  /// Releases successfully acquired resources in reverse acquisition
  /// order, including when a later acquisition fails.
  ///
  /// Returns the operation result only after ownership disposal
  /// completes successfully.
  ///
  /// Preserves the original operation failure and stack trace.
  /// Simultaneous operation and disposal failures are retained
  /// through [ServiceOperationDisposalException].
  Future<T> _run_at<T>(int index, Future<T> Function() operation) async {
    // The recursive boundary has acquired every configured resource.
    // Only now may the actual service operation execute.
    if (index == _acquisitions.length) {
      return operation();
    }

    final lease = await _acquisitions[index]();

    // Preserve the service exception type when shared rollback reports
    // both the inner failure and this scope's failed release.
    final result = await run_with_ownership_rollback(
      lease,
      () => _run_at(index + 1, operation),
      disposal_failure: ServiceOperationDisposalException.new,
    );

    // A failure here must not cause another attempt to release this lease.
    await lease.release();

    return result;
  }
}
