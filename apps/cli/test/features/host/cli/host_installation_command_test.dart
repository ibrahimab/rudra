import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:rudra_cli/src/features/host/cli/host_cli_module.dart';
import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies installation command registration, validation and presentation.
///
/// Native installation composition is substituted with an isolated
/// portable installer and controlled ownership.
void main() {
  late StringBuffer output;
  late StringBuffer errors;
  late _InstallationFixture fixture;

  setUp(() {
    output = StringBuffer();
    errors = StringBuffer();

    fixture = _InstallationFixture();
  });

  /// Creates a CLI containing the isolated host feature.
  ///
  /// The installation factory records explicit composition requests.
  RudraCli create_cli() {
    final cli = RudraCli(output: output, error_output: errors);

    cli.register_module(
      HostCliModule(
        run_host: ({required on_ready}) async {
          fail('Installation must not execute the host.');
        },
        compose_installation: fixture.compose,
        confirm_removal: fixture.confirm,
        output: output,
        error_output: errors,
      ),
    );

    return cli;
  }

  test('production help exposes explicit installation commands', () async {
    final cli = compose_cli(
      output: output,
      error_output: errors,
      start_host: () async => fail('Help must not start the host.'),
      confirm_host_action: (_) async => fail('Help must not prompt.'),
    );

    final status = await cli.run(['host', '--help']);

    expect(status, RudraExitCode.success.value);
    expect(errors.toString(), isEmpty);
    final help = output.toString();
    expect(help, contains('Usage: rudra host <subcommand> [arguments]'));
    expect(help, contains('Available subcommands:'));
    for (final command in [
      'install',
      'login',
      'plan',
      'start',
      'stop',
      'uninstall',
      'verify',
    ]) {
      expect(help, contains(RegExp('^  $command +', multiLine: true)));
    }
  });

  test('host help leaves installation resources untouched', () async {
    final status = await create_cli().run(['help', 'host']);

    expect(status, RudraExitCode.success.value);
    expect(output.toString(), contains('Available subcommands:'));
    expect(errors.toString(), isEmpty);
    expect(fixture.compositions, 0);
    expect(fixture.acquisitions, 0);
    expect(fixture.step.mutations, 0);
    expect(fixture.prompts, isEmpty);
  });

  test('registration does not compose or execute installation', () {
    create_cli();

    expect(fixture.compositions, 0);
    expect(fixture.acquisitions, 0);
    expect(fixture.step.mutations, 0);
  });

  for (final operation in ['plan', 'install', 'verify', 'uninstall']) {
    test('$operation requires an explicit user', () async {
      final status = await create_cli().run(['host', operation]);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(fixture.compositions, 0);
      expect(fixture.acquisitions, 0);
    });

    test('$operation rejects positional arguments', () async {
      final status = await create_cli().run([
        'host',
        operation,
        '--user',
        'alice',
        'unexpected',
      ]);

      expect(status, RudraExitCode.invalid_usage.value);
      expect(fixture.compositions, 0);
    });
  }

  test('rejects a relative bundle path before composition', () async {
    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
      '--bundle',
      'relative/bundle',
    ]);

    expect(status, RudraExitCode.invalid_usage.value);
    expect(fixture.compositions, 0);
  });

  test('planning reports changes without acquiring ownership', () async {
    final status = await create_cli().run([
      'host',
      'plan',
      '--user',
      'alice',
      '--bundle',
      '/fixture/bundle',
    ]);

    expect(status, RudraExitCode.success.value);
    expect(fixture.username, 'alice');
    expect(fixture.bundle_directory, '/fixture/bundle');

    expect(output.toString(), contains('fixture.resource: change_required'));

    expect(fixture.acquisitions, 0);
    expect(fixture.step.mutations, 0);
  });

  test('uninstallation planning uses removal semantics', () async {
    fixture.step.established = true;

    final status = await create_cli().run([
      'host',
      'plan',
      '--user',
      'alice',
      '--uninstall',
    ]);

    expect(status, RudraExitCode.success.value);
    expect(output.toString(), contains('uninstall inspection'));
    expect(output.toString(), contains('change_required'));
    expect(fixture.acquisitions, 0);
    expect(fixture.step.mutations, 0);
  });

  test(
    'machine and purge plans require no user and perform no mutation',
    () async {
      for (final scope in [HostRemovalScope.machine, HostRemovalScope.purge]) {
        final result = await create_cli().run([
          'host',
          'plan',
          '--uninstall',
          '--all',
          if (scope == HostRemovalScope.purge) '--purge',
        ]);
        expect(result, RudraExitCode.success.value);
        expect(fixture.scope, scope);
        expect(fixture.username, isNull);
      }
      expect(fixture.prompts, isEmpty);
      expect(fixture.acquisitions, 0);
    },
  );

  test('purge requires consent before composition or ownership', () async {
    fixture.step.established = true;
    final arguments = ['host', 'uninstall', '--all', '--purge'];
    expect(await create_cli().run(arguments), RudraExitCode.success.value);
    expect(fixture.prompts.single, contains('Permanently delete'));
    expect(fixture.compositions, 0);
    expect(fixture.step.established, isTrue);
    fixture.confirm_purge = true;
    expect(await create_cli().run(arguments), RudraExitCode.success.value);
    expect(fixture.scope, HostRemovalScope.purge);
    expect(fixture.step.established, isFalse);
  });

  test('rejects incompatible removal scopes and source paths', () async {
    for (final arguments in <List<String>>[
      ['uninstall', '--user', 'alice', '--user', 'bob'],
      ['uninstall', '--user', 'alice', '--all'],
      ['uninstall', '--user', 'alice', '--purge'],
      ['uninstall', '--purge'],
      ['plan', '--all'],
      ['plan', '--uninstall', '--all', '--bundle', '/fixture'],
      ['plan', '--uninstall', '--user', 'alice', '--all', '--purge'],
    ]) {
      expect(
        await create_cli().run(['host', ...arguments]),
        RudraExitCode.invalid_usage.value,
      );
    }
    expect(fixture.compositions, 0);
    expect(fixture.prompts, isEmpty);
  });

  test('blocked planning returns a configuration error', () async {
    fixture.step.blocked = true;

    final status = await create_cli().run(['host', 'plan', '--user', 'alice']);

    expect(status, RudraExitCode.configuration_error.value);
    expect(output.toString(), contains('blocked'));
    expect(fixture.acquisitions, 0);
  });

  test('installation executes under exclusive ownership', () async {
    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
      '--bundle',
      '/fixture/bundle',
    ]);

    expect(status, RudraExitCode.success.value);
    expect(fixture.step.established, isTrue);
    expect(fixture.step.mutations, 1);
    expect(fixture.acquisitions, 1);
    expect(fixture.releases, 1);
    expect(fixture.owned, isFalse);

    expect(output.toString(), contains('fixture.resource: applied'));
  });

  test('verification returns success only for satisfied resources', () async {
    final incomplete = await create_cli().run([
      'host',
      'verify',
      '--user',
      'alice',
    ]);

    expect(incomplete, RudraExitCode.configuration_error.value);

    fixture.step.established = true;

    final complete = await create_cli().run([
      'host',
      'verify',
      '--user',
      'alice',
    ]);

    expect(complete, RudraExitCode.success.value);
    expect(fixture.acquisitions, 0);
    expect(fixture.step.mutations, 0);
  });

  test('uninstallation executes the explicit removal operation', () async {
    fixture.step.established = true;

    final status = await create_cli().run([
      'host',
      'uninstall',
      '--user',
      'alice',
    ]);

    expect(status, RudraExitCode.success.value);
    expect(fixture.step.established, isFalse);
    expect(fixture.acquisitions, 1);
    expect(fixture.releases, 1);
  });

  test('blocked installation does not perform step mutations', () async {
    fixture.step.blocked = true;

    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
    ]);

    expect(status, RudraExitCode.configuration_error.value);
    expect(fixture.step.mutations, 0);
    expect(fixture.releases, 1);
    expect(fixture.owned, isFalse);
  });

  test('mutation failure is reported without leaking ownership', () async {
    fixture.step.fail_mutation = true;

    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
    ]);

    expect(status, RudraExitCode.software_error.value);
    expect(output.toString(), contains('fixture.resource: failed'));
    expect(errors.toString(), contains('Controlled mutation failure'));
    expect(fixture.releases, 1);
    expect(fixture.owned, isFalse);
  });

  test('final verification failure does not report success', () async {
    fixture.step.fail_final_verification = true;

    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
    ]);

    expect(status, RudraExitCode.software_error.value);

    expect(
      errors.toString(),
      contains('Final installation verification failed'),
    );

    expect(output.toString(), isNot(contains('Host install completed')));

    expect(fixture.releases, 1);
  });

  test('native contention returns the temporary conflict status', () async {
    fixture.conflict = true;

    final status = await create_cli().run([
      'host',
      'install',
      '--user',
      'alice',
    ]);

    expect(status, RudraExitCode.host_conflict.value);
    expect(fixture.step.mutations, 0);
    expect(fixture.releases, 0);
    expect(errors.toString(), contains('ownership conflict'));
  });

  test('host startup maps machine-wide contention to conflict', () async {
    final cli = RudraCli(error_output: errors);

    cli.register_module(
      HostCliModule(
        run_host: ({required on_ready}) async {
          throw const _BusyException();
        },
        output: output,
        error_output: errors,
      ),
    );

    final status = await cli.run(['host', 'start', '--foreground']);

    expect(status, RudraExitCode.host_conflict.value);
    expect(errors.toString(), contains('during installation'));

    expect(output.toString(), isNot(contains('Host ready')));
  });
}

/// Supplies controlled installation composition and ownership.
final class _InstallationFixture {
  /// Creates an isolated installation responsibility.
  _InstallationFixture() {
    step = _ResourceStep(this);
  }

  /// Number of installation composition requests.
  int compositions = 0;

  /// Number of successful native ownership acquisitions.
  int acquisitions = 0;

  /// Number of native ownership releases.
  int releases = 0;

  /// Whether exclusive ownership is currently retained.
  bool owned = false;

  /// Whether native ownership acquisition must fail.
  bool conflict = false;

  /// Explicit username supplied by command composition.
  String? username;
  HostRemovalScope? scope;
  bool confirm_purge = false;
  final prompts = <String>[];

  Future<bool> confirm(String question) async {
    prompts.add(question);
    return confirm_purge;
  }

  /// Explicit artifact source supplied by command composition.
  String? bundle_directory;

  /// Independently managed synthetic installation resource.
  late final _ResourceStep step;

  /// Composes the isolated application for the supplied identity.
  ///
  /// Records arguments without accessing native resources.
  Future<HostInstallation> compose({
    String? username,
    HostRemovalScope? removal_scope,
    String? bundle_directory,
  }) async {
    compositions++;
    this.username = username;
    scope = removal_scope;
    this.bundle_directory = bundle_directory;

    return HostInstallation(
      installer: HostInstaller(steps: [step]),
      inspect_coordination: () async => true,
      acquire_mutation_ownership: _acquire,
      removal_scope: removal_scope ?? HostRemovalScope.user,
    );
  }

  /// Acquires controlled exclusive installation ownership.
  ///
  /// Throws [_BusyException] when contention is configured.
  Future<HostOwnershipLease> _acquire() async {
    if (conflict) {
      throw const _BusyException();
    }

    expect(owned, isFalse);

    acquisitions++;
    owned = true;

    return _Lease(this);
  }
}

/// Retains controlled installation ownership for one operation.
final class _Lease implements HostOwnershipLease {
  /// Takes ownership of the supplied [fixture]'s acquired resource.
  const _Lease(this.fixture);

  /// Fixture retaining current ownership state.
  final _InstallationFixture fixture;

  /// Releases controlled exclusive ownership.
  @override
  Future<void> release() async {
    expect(fixture.owned, isTrue);

    fixture.owned = false;
    fixture.releases++;
  }
}

/// Represents an independently managed installation resource.
final class _ResourceStep implements HostInstallStep {
  /// Creates the resource for the supplied ownership [fixture].
  _ResourceStep(this.fixture);

  /// Fixture used to verify ownership during native mutation.
  final _InstallationFixture fixture;

  /// Whether the resource is currently installed.
  bool established = false;

  /// Whether inspection must block execution.
  bool blocked = false;

  /// Whether the requested mutation must fail.
  bool fail_mutation = false;

  /// Whether the final post-execution observation must fail.
  bool fail_final_verification = false;

  /// Number of read-only observations.
  int inspections = 0;

  /// Number of successful resource mutations.
  int mutations = 0;

  /// Stable fixture installation responsibility.
  @override
  String get id => 'fixture.resource';

  /// The fixture has no prerequisite responsibilities.
  @override
  Set<String> get prerequisites => const {};

  /// Observes the current resource condition for [operation].
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    inspections++;

    if (fail_final_verification && inspections >= 4) {
      expect(fixture.owned, isTrue);

      return const HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: 'Controlled final verification failure.',
      );
    }

    if (blocked) {
      return const HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: 'Controlled blocked resource.',
      );
    }

    final satisfied = operation == HostInstallOperation.install
        ? established
        : !established;

    return HostInstallInspection(
      disposition: satisfied
          ? HostInstallDisposition.satisfied
          : HostInstallDisposition.change_required,
      description: satisfied
          ? 'Fixture resource satisfied.'
          : 'Fixture resource requires mutation.',
    );
  }

  /// Establishes the fixture resource under acquired ownership.
  @override
  Future<void> install() async {
    expect(fixture.owned, isTrue);

    if (fail_mutation) {
      throw StateError('Controlled mutation failure.');
    }

    established = true;
    mutations++;
  }

  /// Removes the fixture resource under acquired ownership.
  @override
  Future<void> uninstall() async {
    expect(fixture.owned, isTrue);

    established = false;
    mutations++;
  }
}

/// Supplies an isolated native ownership contention classification.
final class _BusyException implements HostInstallationBusyException {
  /// Creates the controlled contention failure.
  const _BusyException();

  @override
  String toString() => 'Controlled installation ownership conflict.';
}
