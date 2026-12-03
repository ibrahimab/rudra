import 'package:rudra_sdk/rudra_sdk.dart';

/// Composes the portable installer with native installation coordination.
///
/// The existing HostInstaller remains responsible for dependency ordering,
/// preflight inspection, mutation execution and per-step verification.
///
/// This application boundary retains native exclusive ownership around
/// installation and uninstallation, including final verification.
///
/// Example:
/// ```dart
/// final plan = await installation.plan();
///
/// if (plan.can_execute) {
///   final result = await installation.install();
///   print(result.is_successful);
/// }
/// ```
final class HostInstallation {
  /// Creates an inactive coordinated installation application.
  ///
  /// [installer] supplies the composed portable installation engine.
  /// [inspect_coordination] inspects native coordination without mutation.
  /// [acquire_mutation_ownership] establishes exclusive native ownership.
  ///
  /// [retire_login] removes the user's login registration during
  /// uninstallation, while exclusive installation ownership is retained.
  ///
  /// Construction performs no resource inspection or mutation.
  HostInstallation({
    required HostInstaller installer,
    required Future<bool> Function() inspect_coordination,
    required Future<HostOwnershipLease> Function() acquire_mutation_ownership,
    Future<void> Function()? retire_login,
  }) : _installer = installer,
       _inspect_coordination = inspect_coordination,
       _acquire_mutation_ownership = acquire_mutation_ownership,
       _retire_login = retire_login;

  /// Existing portable installation orchestration.
  final HostInstaller _installer;

  /// Read-only inspection of native coordination infrastructure.
  final Future<bool> Function() _inspect_coordination;

  /// Acquires exclusive native ownership for explicit mutation.
  final Future<HostOwnershipLease> Function() _acquire_mutation_ownership;

  final Future<void> Function()? _retire_login;

  /// Prevents overlapping operations through this application instance.
  bool _is_busy = false;

  /// Inspects the current resource state for [operation].
  ///
  /// Defaults to installation planning. Native coordination is inspected
  /// without establishing missing resources.
  ///
  /// Returns the portable plan. Native inspection failures propagate.
  Future<HostInstallPlan> plan({
    HostInstallOperation operation = HostInstallOperation.install,
  }) {
    return _exclusive(() async {
      await _inspect_coordination();

      return _installer.plan(operation: operation);
    });
  }

  /// Verifies installed resources without modifying them.
  ///
  /// Returns the portable verification plan.
  ///
  /// Throws [StateError] when the managed resources satisfy their
  /// requirements but native coordination has not been provisioned.
  ///
  /// Native inspection failures propagate.
  Future<HostInstallPlan> verify() {
    return _exclusive(() async {
      final coordinated = await _inspect_coordination();

      final plan = await _installer.verify();

      if (plan.is_satisfied && !coordinated) {
        throw StateError('Installation coordination has not been provisioned.');
      }

      return plan;
    });
  }

  /// Explicitly establishes the composed installation resources.
  ///
  /// Requires exclusive native installation ownership throughout
  /// portable preflight, execution and final verification.
  ///
  /// Returns the portable execution result, including partial failures.
  /// Native acquisition and final verification failures propagate.
  Future<HostInstallResult> install() {
    return _exclusive(() => _mutate(HostInstallOperation.install));
  }

  /// Explicitly removes the intended user's managed resources.
  ///
  /// Requires exclusive native installation ownership. Shared resources
  /// are retained according to their registered contribution policies.
  ///
  /// Returns the portable execution result, including partial failures.
  /// Native acquisition and final verification failures propagate.
  Future<HostInstallResult> uninstall() {
    return _exclusive(() => _mutate(HostInstallOperation.uninstall));
  }

  /// Executes one application [operation] without local overlap.
  ///
  /// Returns the operation's result. The application guard is released
  /// after success or failure.
  ///
  /// Throws [StateError] when another operation is outstanding.
  Future<T> _exclusive<T>(Future<T> Function() operation) async {
    if (_is_busy) {
      throw StateError('A host installation operation is already in progress.');
    }

    _is_busy = true;

    try {
      return await operation();
    } finally {
      _is_busy = false;
    }
  }

  /// Executes a coordinated installation [operation].
  ///
  /// Native coordination is acquired before portable preflight.
  /// First-use coordination acquisition may establish the persistent
  /// machine-wide lock file.
  ///
  /// A successful portable execution receives an additional final
  /// read-only verification while ownership is still acquired.
  ///
  /// Returns the portable execution outcome. Does not roll back
  /// previously completed native changes.
  Future<HostInstallResult> _mutate(HostInstallOperation operation) async {
    final lease = await _acquire_mutation_ownership();

    try {
      final result = switch (operation) {
        HostInstallOperation.install => await _installer.install(),
        HostInstallOperation.uninstall => await _installer.uninstall(
          before_removal: _retire_login,
        ),
      };

      if (result.is_successful) {
        final verification = await _installer.plan(operation: operation);

        if (!verification.is_satisfied) {
          final failures = verification.entries
              .where(
                (entry) =>
                    entry.inspection.disposition !=
                    HostInstallDisposition.satisfied,
              )
              .map(
                (entry) =>
                    '${entry.step_id}: '
                    '${entry.inspection.description}',
              )
              .join('\n');

          throw StateError(
            'Final installation verification failed:\n$failures',
          );
        }
      }

      return result;
    } finally {
      await lease.release();
    }
  }
}
