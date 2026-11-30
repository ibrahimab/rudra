import 'dart:io';

import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_host_service_manager.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_launch_agent_configuration_store.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_inactive_registration_retirement.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_service_commands.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_service_observer.dart';
import 'package:rudra_host/src/plugins/service/macos/native/macos_service_verification.dart';
import 'package:rudra_host/src/plugins/service/macos/startup/macos_start_prerequisites.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../configuration/fixtures/launch_agent_configuration_fixture.dart';

/// Owns disposable configuration resources and a synthetic native service.
///
/// Retains real configuration filesystem validation while substituting
/// launchctl execution, executable availability and operation ownership.
///
/// No actual operating-system service is modified.
///
/// Example:
/// ```dart
/// final fixture = await MacOsServiceManagerFixture.create();
///
/// try {
///   await fixture.install();
///   await fixture.manager.start();
///
///   expect(
///     fixture.native.mutations,
///     ['bootstrap', 'kickstart'],
///   );
/// } finally {
///   await fixture.dispose();
/// }
/// ```
final class MacOsServiceManagerFixture {
  /// Composes isolated service management using [files].
  MacOsServiceManagerFixture._(this.files) {
    configuration = MacOsLaunchAgentConfigurationStore(
      user: files.user,
      home_directory: DarwinHomeDirectory(
        run: (executable, arguments) async => ProcessResult(
          123,
          0,
          'name: ${files.user.name}\n'
              'uid: ${files.user.uid}\n'
              'gid: ${files.user.primary_gid}\n'
              'dir: ${files.home}\n',
          '',
        ),
      ),
    );

    native = NativeServiceFixture(
      uid: files.user.uid,
      configuration_path: files.configuration_path,
      on_read: () {
        observed_ownership.add(owns_operation);
      },
      on_mutation: () {
        expect(owns_operation, isTrue);
      },
    );

    final launchctl = DarwinLaunchctl(
      uid: files.user.uid,
      label: MacOsLaunchAgentConfiguration.label,
      effective_uid: () => files.user.uid,
      run: native.run,
    );

    final observer = MacOsServiceObserver(
      configuration: configuration,
      launchctl: launchctl,
    );

    final commands = MacOsServiceCommands(launchctl: launchctl);

    final verification = MacOsServiceVerification(
      observer: observer,
      maximum_attempts: 3,
      interval: Duration.zero,
    );

    manager = MacOsHostServiceManager(
      configuration: configuration,
      observer: observer,
      commands: commands,
      verification: verification,
      retirement: MacOsInactiveRegistrationRetirement(
        commands: commands,
        verification: verification,
      ),
      startup: MacOsStartPrerequisites(
        require_executable: () async {
          if (!executable_available) {
            throw StateError('Fixture executable unavailable.');
          }
        },
        is_host_owned: () async {
          probe_count++;

          return foreground_owned;
        },
      ),
      lifetime: ServiceOperationLifetime([_acquire]),
    );
  }

  /// Disposable native configuration filesystem resources.
  final LaunchAgentConfigurationFixture files;

  /// Actual managed configuration filesystem implementation.
  late final MacOsLaunchAgentConfigurationStore configuration;

  /// Synthetic native service implementation.
  late final NativeServiceFixture native;

  /// Composed service manager under test.
  late final MacOsHostServiceManager manager;

  /// Whether operation ownership is currently retained.
  bool owns_operation = false;

  /// Number of operation ownership acquisitions.
  int acquisition_count = 0;

  /// Number of operation ownership releases.
  int release_count = 0;

  /// Records whether ownership was retained during each native read.
  final List<bool> observed_ownership = [];

  /// Whether an independent foreground host retains execution ownership.
  bool foreground_owned = false;

  /// Whether the installed production executable is available.
  bool executable_available = true;

  /// Number of independent host execution probes.
  int probe_count = 0;

  /// Establishes disposable service manager test resources.
  static Future<MacOsServiceManagerFixture> create() async {
    final files = await LaunchAgentConfigurationFixture.create();

    try {
      return MacOsServiceManagerFixture._(files);
    } catch (_) {
      await files.dispose();

      rethrow;
    }
  }

  /// Establishes configuration and clears native command history.
  ///
  /// [start_on_login] optionally establishes automatic login startup.
  Future<void> install({bool start_on_login = false}) async {
    await manager.install();

    if (start_on_login) {
      await manager.set_start_on_login(true);
    }

    native.commands.clear();
    observed_ownership.clear();
  }

  /// Establishes substituted operation ownership.
  ///
  /// Native lock semantics are tested independently using actual
  /// cross-process Darwin ownership.
  Future<HostOwnershipLease> _acquire() async {
    expect(owns_operation, isFalse);

    owns_operation = true;
    acquisition_count++;

    return _FixtureLease(() {
      expect(owns_operation, isTrue);

      owns_operation = false;
      release_count++;
    });
  }

  /// Removes disposable fixture resources.
  Future<void> dispose() async {
    expect(owns_operation, isFalse);
    expect(release_count, acquisition_count);

    await files.dispose();
  }
}

/// Synthetic native launchd service and command execution capability.
///
/// Models registration, process execution and activation policy
/// independently.
///
/// Commands are captured for exact lifecycle mutation assertions.
///
/// Example:
/// ```dart
/// final native = fixture.native;
///
/// native.load(is_running: true);
/// native.termination_completes = false;
///
/// await expectLater(
///   fixture.manager.stop(),
///   throwsStateError,
/// );
///
/// expect(native.mutations, ['kill']);
/// ```
final class NativeServiceFixture {
  /// Creates a synthetic service targeting [uid] and [configuration_path].
  ///
  /// [on_read] observes native inspection execution.
  /// [on_mutation] observes explicit native mutation execution.
  NativeServiceFixture({
    required this.uid,
    required this.configuration_path,
    required void Function() on_read,
    required void Function() on_mutation,
  }) : _on_read = on_read,
       _on_mutation = on_mutation;

  /// Synthetic managed native user identifier.
  final int uid;

  /// Actual disposable managed configuration pathname.
  final String configuration_path;

  /// Observes read-only native command execution.
  final void Function() _on_read;

  /// Observes explicit native mutation execution.
  final void Function() _on_mutation;

  /// Captured native command names in execution order.
  final List<String> commands = [];

  /// Whether native registration exists.
  bool registered = false;

  /// Whether the synthetic managed process is executing.
  bool running = false;

  /// Startup policy captured by the currently loaded definition.
  bool loaded_start_on_login = false;

  /// Explicit native activation override, when configured.
  bool? enabled_override;

  /// Whether the graphical login domain is available.
  bool domain_available = true;

  /// Whether service inspection returns an unrecognized failure.
  bool unknown_service = false;

  /// Whether activation policy inspection is unrecognized.
  bool unknown_policy = false;

  /// Whether the registered configuration pathname is incompatible.
  bool foreign_registration = false;

  /// Optional transformation of service diagnostics after state is rendered.
  ///
  /// Allows tests to replay observations without changing the loaded job or
  /// substituting the manager's interpretation.
  String Function(String diagnostic)? transform_service_diagnostic;

  /// Whether bootstrap with RunAtLoad initiates execution.
  bool bootstrap_activates = true;

  /// Number of service reads required before automatic execution appears.
  int automatic_start_delay = 0;

  /// Outstanding synthetic automatic activation observations.
  int _pending_automatic_reads = 0;

  /// Whether successful kickstart establishes execution.
  bool kickstart_activates = true;

  /// Whether successful SIGTERM requests terminate execution.
  bool termination_completes = true;

  /// Native mutating command that should return an unsuccessful result.
  String? failure_command;

  /// Fully qualified graphical login domain.
  String get domain => 'gui/$uid';

  /// Fully qualified managed native service target.
  String get target => '$domain/${MacOsLaunchAgentConfiguration.label}';

  /// Returns captured mutating commands without inspection commands.
  List<String> get mutations =>
      commands.where((command) => !command.startsWith('print')).toList();

  /// Establishes a synthetic native registration independently of
  /// a service management operation.
  ///
  /// [start_on_login] selects the loaded configuration policy.
  /// [is_running] selects the observed execution condition.
  void load({bool start_on_login = false, bool is_running = false}) {
    registered = true;
    running = is_running;
    loaded_start_on_login = start_on_login;
  }

  /// Executes a synthetic native [executable] with [arguments].
  ///
  /// Validates exact command targeting and records execution order.
  ///
  /// Returns controlled native observations and mutation outcomes.
  Future<ProcessResult> run(String executable, List<String> arguments) async {
    expect(executable, '/bin/launchctl');

    final command = arguments.first;

    commands.add(command);

    if (command == 'print') {
      _on_read();

      if (arguments[1] == domain) {
        return domain_available
            ? _success('$domain = {\n}')
            : ProcessResult(123, 112, '', 'Domain unavailable');
      }

      expect(arguments, ['print', target]);

      return _inspect_service();
    }

    if (command == 'print-disabled') {
      _on_read();

      expect(arguments, ['print-disabled', domain]);

      return _inspect_policy();
    }

    _on_mutation();

    if (command == failure_command) {
      return ProcessResult(123, 5, '', 'Synthetic native failure: $command');
    }

    switch (command) {
      case 'bootstrap':
        expect(arguments, ['bootstrap', domain, configuration_path]);

        expect(registered, isFalse);

        final configuration = MacOsLaunchAgentConfiguration.recognize(
          File(configuration_path).readAsStringSync(),
        )!;

        load(start_on_login: configuration.start_on_login);

        if (loaded_start_on_login && bootstrap_activates) {
          if (automatic_start_delay == 0) {
            running = true;
          } else {
            _pending_automatic_reads = automatic_start_delay;
          }
        }

        return _success();

      case 'kickstart':
        expect(arguments, ['kickstart', '-p', target]);
        expect(registered, isTrue);

        if (kickstart_activates) {
          running = true;
        }

        return _success('4321\n');

      case 'kill':
        expect(arguments, ['kill', 'SIGTERM', target]);
        expect(registered, isTrue);
        expect(running, isTrue);

        if (termination_completes) {
          running = false;
        }

        return _success();

      case 'bootout':
        expect(arguments, ['bootout', target]);
        expect(registered, isTrue);

        // A service manager must never use bootout as an implicit
        // forced termination mechanism.
        expect(running, isFalse);

        registered = false;

        return _success();

      case 'enable':
        expect(arguments, ['enable', target]);

        enabled_override = true;

        return _success();

      case 'disable':
        expect(arguments, ['disable', target]);

        enabled_override = false;

        return _success();

      default:
        throw StateError('Unexpected native fixture command: $command');
    }
  }

  /// Returns the synthetic current native registration observation.
  ///
  /// Automatic bootstrap activation may become visible only after
  /// subsequent read-only observations.
  ProcessResult _inspect_service() {
    if (unknown_service) {
      return ProcessResult(123, 5, '', 'Unknown native condition');
    }

    if (!registered) {
      const label = MacOsLaunchAgentConfiguration.label;

      return ProcessResult(
        123,
        113,
        '',
        'Bad request.\n'
            'Could not find service "$label" '
            'in domain for user gui: $uid',
      );
    }

    // Advance simulated automatic activation through observation
    // count rather than elapsed wall-clock time. This permits
    // deterministic testing of transitional execution conditions.
    if (_pending_automatic_reads > 0) {
      _pending_automatic_reads--;

      if (_pending_automatic_reads == 0) {
        running = true;
      }
    }

    const executable = MacOsLaunchAgentConfiguration.executable_path;

    final path = foreign_registration
        ? '$configuration_path.unrelated'
        : configuration_path;

    final state = running
        ? 'running'
        : _pending_automatic_reads > 0
        ? 'spawn scheduled'
        : 'not running';

    final properties = loaded_start_on_login
        ? 'runatload | inferred program'
        : 'inferred program';

    final diagnostic =
        '''
$target = {
\tactive count = ${running ? 1 : 0}
\tpath = $path
\ttype = LaunchAgent
\tstate = $state
\tprogram = $executable
\targuments = {
\t\t$executable
\t\thost
\t\tstart
\t\t--foreground
\t}
${running ? '\tpid = 4321' : ''}
\tdefault environment = {
\t\tPATH => /usr/bin:/bin:/usr/sbin:/sbin
\t}
\tenvironment = {
\t\tOSLogRateLimit => 64
\t\tXPC_SERVICE_NAME => ${MacOsLaunchAgentConfiguration.label}
\t}
\tdomain = gui/$uid [100021]
\tumask = 7
\tasid = 100021
\tproperties = $properties
}
''';
    return _success(
      transform_service_diagnostic?.call(diagnostic) ?? diagnostic,
    );
  }

  /// Returns the synthetic native activation override observation.
  ProcessResult _inspect_policy() {
    if (unknown_policy) {
      return _success('unrecognized policy representation');
    }

    const label = MacOsLaunchAgentConfiguration.label;

    final override = enabled_override;

    final entry = override == null
        ? ''
        : '\t"$label" => ${override ? 'enabled' : 'disabled'}';

    return _success('disabled services = {\n$entry\n}');
  }

  /// Creates a successful native result containing optional [output].
  ProcessResult _success([String output = '']) =>
      ProcessResult(123, 0, output, '');
}

/// Substituted operation ownership lease.
final class _FixtureLease implements HostOwnershipLease {
  /// Creates a lease using the supplied [release] responsibility.
  const _FixtureLease(this._release);

  /// Substituted ownership disposal responsibility.
  final void Function() _release;

  /// Releases the substituted operation ownership.
  @override
  Future<void> release() async => _release();
}
