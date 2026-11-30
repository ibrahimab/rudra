import 'package:rudra_sdk/rudra_sdk.dart';

import '../lifecycle/service_operation_lifetime.dart';
import '../lifecycle/service_operation_runner.dart';
import '../lifecycle/service_operation_step.dart';

import 'installation/macos_service_installation.dart';
import 'installation/macos_service_uninstallation.dart';

import 'native/macos_inactive_registration_retirement.dart';
import 'native/macos_service_commands.dart';
import 'native/macos_service_observation.dart';
import 'native/macos_service_observer.dart';
import 'native/macos_service_verification.dart';

import 'policy/macos_service_activation_policy.dart';
import 'policy/macos_service_login_policy.dart';

import 'shutdown/macos_request_service_shutdown.dart';
import 'shutdown/macos_service_stop_context.dart';
import 'shutdown/macos_verify_service_shutdown.dart';

import 'startup/macos_activate_service.dart';
import 'startup/macos_register_for_start.dart';
import 'startup/macos_service_start_context.dart';
import 'startup/macos_start_prerequisites.dart';
import 'startup/macos_verify_service_start.dart';

import 'macos_launch_agent_configuration_store.dart';

/// Composes explicit native macOS host service lifecycles.
///
/// The manager defines operation sequencing. Individual lifecycle
/// steps own native responsibilities, the runner executes them,
/// and the lifetime wrapper retains operation ownership.
///
/// Configuration, activation policy, native registration and
/// managed process execution remain separate responsibilities.
///
/// Construction performs no native operations.
///
/// Example:
/// ```dart
/// final service = registry.require<HostServiceManager>();
///
/// await service.install();
/// await service.start();
///
/// final status = await service.inspect();
/// print(status.is_running);
/// ```
final class MacOsHostServiceManager implements HostServiceManager {
  /// Creates an inactive native service manager.
  ///
  /// [configuration] supplies managed filesystem operations.
  /// [observer] supplies read-only native observations.
  /// [commands] supplies explicit launchctl mutations.
  /// [verification] supplies bounded lifecycle verification.
  /// [startup] validates native activation prerequisites.
  /// [retirement] retires recognized inactive registrations.
  /// [lifetime] establishes ordered cross-process ownership.
  ///
  /// Trusted composition must supply collaborators targeting
  /// the same native user and canonical service definition.
  const MacOsHostServiceManager({
    required MacOsLaunchAgentConfigurationStore configuration,
    required MacOsServiceObserver observer,
    required MacOsServiceCommands commands,
    required MacOsServiceVerification verification,
    required MacOsStartPrerequisites startup,
    required MacOsInactiveRegistrationRetirement retirement,
    required ServiceOperationLifetime lifetime,
  }) : _configuration = configuration,
       _observer = observer,
       _commands = commands,
       _verification = verification,
       _startup = startup,
       _retirement = retirement,
       _lifetime = lifetime;

  /// Managed configuration filesystem capability.
  final MacOsLaunchAgentConfigurationStore _configuration;

  /// Read-only native service observation capability.
  final MacOsServiceObserver _observer;

  /// Explicit native mutation capability.
  final MacOsServiceCommands _commands;

  /// Bounded native lifecycle verification.
  final MacOsServiceVerification _verification;

  /// Native startup prerequisite validation.
  final MacOsStartPrerequisites _startup;

  /// Explicit inactive native registration retirement.
  final MacOsInactiveRegistrationRetirement _retirement;

  /// Complete cross-process service operation lifetime.
  final ServiceOperationLifetime _lifetime;

  /// Returns independently observed native service conditions.
  ///
  /// Does not acquire mutation ownership or modify native resources.
  @override
  Future<HostServiceStatus> inspect() async =>
      (await _observer.observe()).status;

  /// Establishes canonical managed service configuration.
  ///
  /// Existing configuration and native activation policy remain
  /// unchanged. Native execution is not requested.
  @override
  Future<void> install() => _run<MacOsServiceInstallContext>(
    context: (observed) => (observed: observed),
    steps: [
      MacOsInstallServiceConfiguration(configuration: _configuration),
      MacOsVerifyServiceInstallation(observer: _observer),
    ],
  );

  /// Removes inactive managed service configuration.
  ///
  /// Retires an inactive native registration when necessary.
  /// Does not implicitly terminate active service execution.
  @override
  Future<void> uninstall() => _run<MacOsServiceUninstallContext>(
    context: (observed) => (observed: observed, bootout_result: null),
    steps: [
      MacOsRetireServiceForUninstall(retirement: _retirement),
      MacOsRemoveServiceConfiguration(
        configuration: _configuration,
        observer: _observer,
      ),
      MacOsVerifyServiceUninstallation(observer: _observer),
    ],
  );

  /// Establishes and confirms managed native process execution.
  ///
  /// Does not implicitly install, enable or replace the service.
  /// Native execution does not establish application readiness.
  @override
  Future<void> start() => _run<MacOsServiceStartContext>(
    context: (observed) =>
        (observed: observed, bootstrap_result: null, kickstart_result: null),
    steps: [
      MacOsRegisterForStart(prerequisites: _startup, commands: _commands),
      MacOsActivateService(
        prerequisites: _startup,
        verification: _verification,
        commands: _commands,
      ),
      MacOsVerifyServiceStart(verification: _verification),
    ],
  );

  /// Requests graceful managed process termination and verifies
  /// native inactivity.
  ///
  /// Preserves configuration, registration and activation policy.
  /// Independently started foreground hosts remain untouched.
  @override
  Future<void> stop() => _run<MacOsServiceStopContext>(
    context: (observed) => (observed: observed, termination_result: null),
    steps: [
      MacOsRequestServiceShutdown(commands: _commands),
      MacOsVerifyServiceShutdown(verification: _verification),
    ],
  );

  /// Permits subsequent managed activation without starting execution.
  @override
  Future<void> enable() => _set_enabled(true);

  /// Prevents subsequent managed activation without terminating execution.
  @override
  Future<void> disable() => _set_enabled(false);

  /// Establishes the explicitly requested automatic login startup policy.
  ///
  /// [enabled] selects the new startup policy.
  ///
  /// Actual changes require inactive service execution and may
  /// retire an inactive native registration before replacement.
  @override
  Future<void> set_start_on_login(bool enabled) =>
      _run<MacOsServiceLoginContext>(
        context: (observed) =>
            (observed: observed, start_on_login: enabled, bootout_result: null),
        steps: [
          MacOsRetireServiceForLoginPolicy(retirement: _retirement),
          MacOsWriteServiceLoginPolicy(
            configuration: _configuration,
            observer: _observer,
          ),
          MacOsVerifyServiceLoginPolicy(observer: _observer),
        ],
      );

  /// Composes the native activation policy lifecycle for [enabled].
  ///
  /// Enabling and disabling share the same operation responsibilities
  /// without duplicating implementation mechanics.
  Future<void> _set_enabled(bool enabled) =>
      _run<MacOsServiceActivationContext>(
        context: (observed) =>
            (observed: observed, enabled: enabled, policy_result: null),
        steps: [
          MacOsSetServiceActivationPolicy(commands: _commands),
          MacOsVerifyServiceActivationPolicy(observer: _observer),
        ],
      );

  /// Executes operation-specific [steps] within native ownership.
  ///
  /// [context] constructs the immutable initial operation context
  /// from an observation obtained after ownership acquisition.
  ///
  /// [T] identifies the operation-specific context.
  ///
  /// Ownership encompasses initial observation, every lifecycle
  /// responsibility and final verification.
  ///
  /// Native execution and ownership disposal failures propagate.
  Future<void> _run<T>({
    required T Function(MacOsServiceObservation) context,
    required List<ServiceOperationStep<T>> steps,
  }) {
    return _lifetime.run<void>(() async {
      // Initial observations must be obtained after native ownership
      // acquisition so cooperating service mutations cannot invalidate
      // the operation's prerequisites before its first lifecycle step.
      final observed = await _observer.observe();

      // The typed runner owns sequential evidence propagation.
      // The enclosing lifetime retains ownership through every step,
      // including final outcome verification and unsuccessful execution.
      await ServiceOperationRunner<T>().run(
        context: context(observed),
        steps: steps,
      );
    });
  }
}
