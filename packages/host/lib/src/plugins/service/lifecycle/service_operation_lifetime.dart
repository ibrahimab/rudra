import 'package:rudra_sdk/rudra_sdk.dart';

/// Acquires ownership for an explicit service operation lifetime.
///
/// The returned lease belongs to the consuming lifetime wrapper.
typedef ServiceOwnershipAcquisition = Future<HostOwnershipLease> Function();

/// Reports an operation failure accompanied by a disposal failure.
///
/// Preserves both failures and their original stack traces.
///
/// A disposal failure must not silently replace the primary
/// native operation failure.
///
/// Example:
/// ```dart
/// try {
///   await lifetime.run(execute_service_operation);
/// } on ServiceOperationDisposalException catch (error) {
///   print(error.operation_error);
///   print(error.disposal_error);
///   rethrow;
/// }
/// ```
final class ServiceOperationDisposalException implements Exception {
  /// Creates a combined failure from operation and disposal evidence.
  ///
  /// [operation_error] and [operation_stack] describe the primary
  /// failure.
  ///
  /// [disposal_error] and [disposal_stack] describe the subsequent
  /// ownership release failure.
  const ServiceOperationDisposalException({
    required this.operation_error,
    required this.operation_stack,
    required this.disposal_error,
    required this.disposal_stack,
  });

  /// Primary operation failure.
  final Object operation_error;

  /// Original primary failure stack trace.
  final StackTrace operation_stack;

  /// Ownership disposal failure.
  final Object disposal_error;

  /// Original disposal failure stack trace.
  final StackTrace disposal_stack;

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
/// Example:
/// ```dart
/// final lifetime = ServiceOperationLifetime([
///   acquire_machine_coordination,
///   acquire_service_ownership,
/// ]);
///
/// await lifetime.run(() => runner.run(
///   context: initial_context,
///   steps: steps,
/// ));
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
  /// through ServiceOperationDisposalException.
  Future<T> _run_at<T>(int index, Future<T> Function() operation) async {
    // The recursive boundary has acquired every configured resource.
    // Only now may the actual service operation execute.
    if (index == _acquisitions.length) {
      return operation();
    }

    final lease = await _acquisitions[index]();

    late final T result;

    try {
      // The current lease remains retained while the next ownership
      // scope acquires its resource and executes its responsibilities.
      result = await _run_at(index + 1, operation);
    } catch (error, stack) {
      await _release_after_failure(
        lease: lease,
        operation_error: error,
        operation_stack: stack,
      );

      // Successful disposal must not replace the original
      // operation failure or its stack trace.
      Error.throwWithStackTrace(error, stack);
    }

    // Keep successful-path disposal outside the catch boundary.
    // A release failure must not cause another release attempt.
    await lease.release();

    return result;
  }

  /// Releases [lease] following unsuccessful operation execution.
  ///
  /// [operation_error] and [operation_stack] retain the original
  /// operation or subsequent acquisition failure.
  ///
  /// Returns after successful ownership disposal. The caller remains
  /// responsible for propagating the original operation failure.
  ///
  /// Throws [ServiceOperationDisposalException] if disposal also
  /// fails, preserving both failure objects and stack traces.
  ///
  /// Does not repeat an unsuccessful ownership release.
  Future<void> _release_after_failure({
    required HostOwnershipLease lease,
    required Object operation_error,
    required StackTrace operation_stack,
  }) async {
    try {
      await lease.release();
    } catch (disposal_error, disposal_stack) {
      throw ServiceOperationDisposalException(
        operation_error: operation_error,
        operation_stack: operation_stack,
        disposal_error: disposal_error,
        disposal_stack: disposal_stack,
      );
    }
  }
}
