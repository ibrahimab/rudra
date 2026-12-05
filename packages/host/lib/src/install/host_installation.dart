import 'package:rudra_sdk/rudra_sdk.dart';

/// Composes the portable installer with native installation coordination.
///
/// The existing [HostInstaller] remains responsible for dependency ordering,
/// preflight inspection, mutation execution and per-step verification.
///
/// This application boundary retains native exclusive ownership around
/// installation and uninstallation, including final verification.
///
/// Supply the configured native installation application. This example only
/// inspects the plan.
///
/// ```dart
/// import 'package:rudra_host/rudra_host.dart';
///
/// Future<void> main() async {
///   Future<void> inspect_installation(HostInstallation installation) async {
///     final plan = await installation.plan(); // returns: HostInstallPlan
///     print(plan.is_satisfied);
///     // prints: whether the selected installation plan is already satisfied
///   }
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
    Future<void> Function()? inspect_removal_ownership,
    HostRemovalScope removal_scope = HostRemovalScope.user,
    String? coordination_path,
    Future<void> Function(HostOwnershipLease)? retire_coordination,
  }) : _installer = installer,
       _inspect_coordination = inspect_coordination,
       _acquire_mutation_ownership = acquire_mutation_ownership,
       _retire_login = retire_login,
       _inspect_removal_ownership = inspect_removal_ownership,
       _removal_scope = removal_scope,
       _coordination_path = coordination_path,
       _retire_coordination = retire_coordination;

  /// Existing portable installation orchestration.
  final HostInstaller _installer;

  /// Read-only inspection of native coordination infrastructure.
  final Future<bool> Function() _inspect_coordination;

  /// Acquires exclusive native ownership for explicit mutation.
  final Future<HostOwnershipLease> Function() _acquire_mutation_ownership;

  final Future<void> Function()? _retire_login;

  final Future<void> Function()? _inspect_removal_ownership;
  final HostRemovalScope _removal_scope;
  final String? _coordination_path;
  final Future<void> Function(HostOwnershipLease)? _retire_coordination;

  static const _coordination_id = 'installation.coordination';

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
      final coordinated = await _inspect_coordination();
      if (operation == HostInstallOperation.install) {
        _require_installation_scope();
        return _installer.plan();
      }
      await _inspect_removal_ownership?.call();
      final plan = await _installer.plan(operation: operation);
      final path = _coordination_path;
      if (path == null) return plan;
      return HostInstallPlan(
        operation: operation,
        entries: [
          ...plan.entries,
          HostInstallPlanEntry(
            step_id: _coordination_id,
            inspection: HostInstallInspection(
              disposition: coordinated && _retire_coordination != null
                  ? HostInstallDisposition.change_required
                  : HostInstallDisposition.satisfied,
              description: !coordinated
                  ? 'Absent: $path.'
                  : _retire_coordination == null
                  ? 'Retain $path to coordinate remaining installations.'
                  : 'Retire $path after all other resources are verified.',
            ),
          ),
        ],
      );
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
      _require_installation_scope();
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
    _require_installation_scope();
    return _exclusive(() => _mutate(HostInstallOperation.install));
  }

  /// Explicitly removes the resources in the composed removal scope.
  ///
  /// Requires exclusive native installation ownership. Shared resources
  /// are retained according to their registered contribution policies.
  ///
  /// Returns the portable execution result, including partial failures.
  /// Native acquisition and final verification failures propagate.
  Future<HostInstallResult> uninstall({bool confirm_purge = false}) {
    if (_removal_scope == HostRemovalScope.purge && !confirm_purge) {
      throw StateError(
        'Permanent deletion of Rudra workflow history requires confirmation.',
      );
    }
    return _exclusive(() => _mutate(HostInstallOperation.uninstall));
  }

  void _require_installation_scope() {
    if (_removal_scope != HostRemovalScope.user) {
      throw StateError('Installation requires an explicitly selected user.');
    }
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
      var result = switch (operation) {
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

          result = HostInstallResult(
            operation: operation,
            entries: [
              ...result.entries,
              HostInstallStepResult(
                step_id: 'installation.final_verification',
                status: HostInstallStepStatus.failed,
                description:
                    'Final resource verification found changes:\n$failures',
                error: StateError(
                  'Final installation verification failed:\n$failures',
                ),
              ),
            ],
          );
        }
      }

      final path = _coordination_path;
      if (operation == HostInstallOperation.install || path == null)
        return result;
      final retire = _retire_coordination;
      HostInstallStepResult coordination;
      if (retire == null) {
        coordination = HostInstallStepResult(
          step_id: _coordination_id,
          status: HostInstallStepStatus.unchanged,
          description: 'Retained $path to coordinate remaining installations.',
        );
      } else if (!result.is_successful) {
        coordination = HostInstallStepResult(
          step_id: _coordination_id,
          status: HostInstallStepStatus.not_attempted,
          description: '$path remains for a safe retry.',
        );
      } else {
        try {
          await retire(lease);
          coordination = HostInstallStepResult(
            step_id: _coordination_id,
            status: HostInstallStepStatus.applied,
            description: 'Removed $path as the final operation.',
          );
        } catch (error, stack_trace) {
          coordination = HostInstallStepResult(
            step_id: _coordination_id,
            status: HostInstallStepStatus.failed,
            description: 'Could not retire $path.',
            error: error,
            stack_trace: stack_trace,
          );
        }
      }
      return HostInstallResult(
        operation: operation,
        entries: [...result.entries, coordination],
      );
    } finally {
      await lease.release();
    }
  }
}
