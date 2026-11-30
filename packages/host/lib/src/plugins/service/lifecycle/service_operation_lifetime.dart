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
  /// Each recursive scope owns exactly one acquired resource.
  /// This guarantees reverse-order disposal, including failures
  /// during acquisition of subsequent ownership resources.
  Future<T> _run_at<T>(int index, Future<T> Function() operation) async {
    if (index == _acquisitions.length) {
      return operation();
    }

    final lease = await _acquisitions[index]();

    late final T result;

    try {
      result = await _run_at(index + 1, operation);
    } catch (error, stack) {
      try {
        await lease.release();
      } catch (disposal_error, disposal_stack) {
        throw ServiceOperationDisposalException(
          operation_error: error,
          operation_stack: stack,
          disposal_error: disposal_error,
          disposal_stack: disposal_stack,
        );
      }

      Error.throwWithStackTrace(error, stack);
    }

    await lease.release();

    return result;
  }
}
