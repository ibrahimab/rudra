import 'dart:io';

/// Reports an unsuccessful native launchctl operation.
///
/// Retains the original native result for diagnostic inspection.
///
/// A failed mutating operation does not establish that the native
/// service remained unchanged.
///
/// Example:
/// ```dart
/// throw MacOsLaunchctlFailure(
///   operation: 'bootstrap',
///   result: result,
/// );
/// ```
final class MacOsLaunchctlFailure implements Exception {
  /// Creates a native failure for [operation] and its original [result].
  const MacOsLaunchctlFailure({required this.operation, required this.result});

  /// Native operation that did not complete successfully.
  final String operation;

  /// Original native exit status and diagnostic output.
  final ProcessResult result;

  /// Returns a diagnostic description without interpreting the failure
  /// as evidence of service absence or successful termination.
  @override
  String toString() =>
      'Native launchctl operation failed: $operation '
      '(exit status ${result.exitCode}).\n'
      'stdout: ${result.stdout}\n'
      'stderr: ${result.stderr}';
}
