import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';
import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../support/cli_host_fixture.dart';

/// Verifies production SDK and CLI application composition.
///
/// Unit tests inject a deterministic [TargetInspector] through
/// the public Rudra SDK.
///
/// The macOS integration test exercises the real native adapter
/// using an isolated temporary filesystem fixture.
///
/// Rudra itself performs only read-only inspection operations.
void main() {
  group('ProductSdkComposition', () {
    test('selects native connectivity without opening a session', () {
      final composition = ProductSdkComposition.for_current_host();

      expect(
        composition.working_directory.value,
        Directory.current.absolute.path,
      );
      expect(composition.connection_params.transport, isNull);
      expect(composition.sdk.is_connected, isFalse);
      expect(composition.sdk.resources_released, isTrue);
    });

    test('registers SDK-backed commands with injected composition', () {
      final inspector = _RecordingInspector();

      final composition = CliHostFixture(inspector: inspector)
          .composition(directory: TargetPath('/fixture'));

      final cli = compose_cli(sdk_composition: composition);

      expect(cli.command_names, containsAll(['about', 'ls']));

      expect(
        cli.module_ids,
        containsAll(['rudra.product.about', 'rudra.product.filesystem']),
      );

      // Application composition must not inspect anything.
      expect(inspector.listed_directories, isEmpty);
      expect(inspector.inspected_paths, isEmpty);
    });

    test('executes ls through the injected SDK', () async {
      final directory = TargetPath('/fixture');

      final file = FilesystemEntry(
        path: TargetPath('/fixture/example.txt'),
        kind: FilesystemEntryKind.regularFile,
        metadata: FilesystemMetadata(logical_size_bytes: 2048),
      );

      final inspector = _RecordingInspector(
        children: [file.path],
        entries: {file.path.value: file},
      );

      final composition = CliHostFixture(inspector: inspector)
          .composition(directory: directory);

      final output = StringBuffer();
      final errors = StringBuffer();

      final cli = compose_cli(
        sdk_composition: composition,
        output: output,
        error_output: errors,
      );

      final status = await cli.run(['ls']);

      expect(status, RudraExitCode.success.value);

      expect(inspector.listed_directories.map((path) => path.value), [
        directory.value,
      ]);

      expect(inspector.inspected_paths.map((path) => path.value), [
        file.path.value,
      ]);

      expect(
        output.toString(),
        contains(RegExp(r'regularFile +2048 +/fixture/example\.txt')),
      );

      expect(errors.toString(), isEmpty);
      expect(composition.sdk.resources_released, isTrue);
    });

    test('preserves existing product command registration', () {
      final composition = CliHostFixture(inspector: _RecordingInspector())
          .composition();

      final cli = compose_cli(sdk_composition: composition);

      expect(cli.command_names, contains('about'));
      expect(cli.command_names, contains('ls'));

      // Development commands must remain excluded.
      for (final name in ['check', 'test', 'format', 'analyze', 'build']) {
        expect(cli.command_names, isNot(contains(name)));
      }
    });
  });

  test(
    'host connection is deferred until an operational command validates',
    () async {
      final transport = _UnavailableTransport();

      for (final (arguments, expected) in [
        (['--help'], RudraExitCode.success),
        (['about'], RudraExitCode.success),
        (['ls', '/first', '/second'], RudraExitCode.invalid_usage),
        (['explore', ''], RudraExitCode.invalid_usage),
        (['workflow', 'start', 'relative'], RudraExitCode.invalid_usage),
        (['workflow', 'stop', 'unexpected'], RudraExitCode.invalid_usage),
        (['host', 'start'], RudraExitCode.host_unavailable),
      ]) {
        final composition = ProductSdkComposition(
          sdk: RudraSdk(),
          working_directory: TargetPath('/fixture'),
          connection_params: ConnectionParams(transport: transport),
        );
        final output = StringBuffer();
        final errors = StringBuffer();
        final status = await compose_cli(
          sdk_composition: composition,
          output: output,
          error_output: errors,
          start_host: () async => RudraExitCode.host_unavailable.value,
        ).run(arguments);
        expect(
          status,
          expected.value,
          reason: 'rudra ${arguments.join(' ')}\n$output$errors',
        );
        if (arguments.singleOrNull == '--help') {
          expect(
            output.toString(),
            contains('Usage: rudra <command> [arguments]'),
          );
          expect(errors.toString(), isEmpty);
        }
        expect(composition.sdk.resources_released, isTrue);
      }
      expect(transport.attempts, 0);
    },
  );

  test('unavailable host is explicit for every operational command', () async {
    final transport = _UnavailableTransport();

    for (final arguments in <List<String>>[
      [],
      ['ls'],
      ['explore'],
      ['workflow', 'start'],
      ['workflow', 'stop'],
    ]) {
      final output = StringBuffer();
      final errors = StringBuffer();
      final composition = ProductSdkComposition(
        sdk: RudraSdk(),
        working_directory: TargetPath('/fixture'),
        connection_params: ConnectionParams(transport: transport),
      );

      final status = await compose_cli(
        sdk_composition: composition,
        output: output,
        error_output: errors,
        explorer_terminal_host_factory: () =>
            fail('Unavailable host must not open a terminal.'),
      ).run(arguments);

      expect(status, RudraExitCode.host_unavailable.value);
      expect(errors.toString(), contains('Rudra Host unavailable'));
      expect(output.toString(), isEmpty);
      expect(composition.sdk.resources_released, isTrue);
      await expectLater(composition.sdk.connect(), throwsStateError);
    }
    expect(transport.attempts, 5);
  });

  test(
    'Explorer delegates local absence once, then exits without reopening',
    () async {
      final transport = _UnavailableTransport(
        const LocalHostUnavailableException('/fixture/rudra.sock'),
      );
      final prompts = <String>[];
      var delegated = 0;
      for (final (arguments, accepts, expected) in [
        (['explore'], false, RudraExitCode.host_unavailable.value),
        (['explore'], true, RudraExitCode.host_conflict.value),
        (['host', 'start'], true, RudraExitCode.host_conflict.value),
      ]) {
        final cli = compose_cli(
          sdk_composition: _use_native_fixture(transport),
          output: StringBuffer(),
          error_output: StringBuffer(),
          explorer_terminal_host_factory: () =>
              fail('Explorer reopened after delegation.'),
          confirm_host_action: (prompt) async {
            prompts.add(prompt);
            return accepts;
          },
          start_host: () async {
            delegated++;
            return RudraExitCode.host_conflict.value;
          },
        );
        expect(await cli.run(arguments), expected);
      }
      expect(delegated, 2);
      expect(prompts, hasLength(2));
      expect(transport.attempts, 2);
    },
  );

  test('Explorer does not offer startup for authorization or configuration failures', () async {
    for (final failure in [
      StateError('Connected peer does not match the trusted owner.'),
      const FileSystemException('Unsafe endpoint metadata.'),
    ]) {
      final cli = compose_cli(
        sdk_composition: _use_native_fixture(_UnavailableTransport(failure)),
        output: StringBuffer(),
        error_output: StringBuffer(),
        confirm_host_action: (_) =>
            fail('An unavailable host was not established.'),
        start_host: () => fail('Startup was not requested.'),
      );
      expect(await cli.run(['explore']), RudraExitCode.host_unavailable.value);
    }
  });

  group('Native production composition', () {
    test(
      'lists a real macOS directory through the SDK',
      () async {
        final fixture = await Directory.systemTemp.createTemp(
          'rudra-product-test-',
        );

        try {
          final file = File('${fixture.path}/example.txt');

          await file.writeAsString('rudra');

          final output = StringBuffer();
          final errors = StringBuffer();

          final host = CliHostFixture(inspector: MacOsTargetInspector());
          final cli = compose_cli(
            sdk_composition: host.composition(),
            output: output,
            error_output: errors,
          );

          final status = await cli.run(['ls', fixture.path]);

          expect(status, RudraExitCode.success.value);

          expect(
            output.toString(),
            contains(RegExp('regularFile +5 +${RegExp.escape(file.path)}')),
          );

          expect(errors.toString(), isEmpty);
        } finally {
          // Test infrastructure removes its own fixture.
          // Rudra does not perform this deletion.
          await fixture.delete(recursive: true);
        }
      },
      skip: !Platform.isMacOS
          ? 'Native production adapter currently requires macOS.'
          : false,
    );
  });
}

/// Records filesystem inspection operations for composition tests.
///
/// All observations are supplied in memory.
///
/// This fake implements the established [TargetInspector] contract.
/// It does not perform native filesystem I/O.
final class _RecordingInspector implements TargetInspector {
  /// Creates a deterministic inspection fixture.
  ///
  /// [children] supplies paths discovered during enumeration.
  ///
  /// [entries] supplies inspected filesystem entries.
  _RecordingInspector({
    List<TargetPath> children = const [],
    Map<String, FilesystemEntry> entries = const {},
  }) : _children = List<TargetPath>.unmodifiable(children),
       _entries = Map<String, FilesystemEntry>.unmodifiable(entries);

  /// Immediate children exposed by directory enumeration.
  final List<TargetPath> _children;

  /// Configured observations indexed by target-native path.
  final Map<String, FilesystemEntry> _entries;

  /// Records requested directory paths.
  final List<TargetPath> listed_directories = [];

  /// Records individual entry inspection requests.
  final List<TargetPath> inspected_paths = [];

  /// Enumerates configured immediate children.
  ///
  /// Enumeration is lazy and performs no real filesystem I/O.
  @override
  Stream<TargetPath> list_directory(TargetPath path) async* {
    listed_directories.add(path);

    for (final child in _children) {
      yield child;
    }
  }

  /// Inspects a configured filesystem entry.
  ///
  /// Unexpected paths produce a failure rather than fabricated
  /// metadata or a misleading successful observation.
  @override
  Future<FilesystemEntry> inspect(TargetPath path) async {
    inspected_paths.add(path);

    final entry = _entries[path.value];

    if (entry == null) {
      throw StateError('No test entry configured for ${path.value}');
    }

    return entry;
  }

  /// Rejects unexpected capability discovery.
  @override
  Future<TargetCapabilities> capabilities_for(TargetPath path) async {
    throw StateError('Unexpected capabilities_for call: ${path.value}');
  }

  /// Rejects unexpected symbolic-link destination requests.
  @override
  Future<TargetPath> read_symbolic_link(TargetPath path) async {
    throw StateError('Unexpected read_symbolic_link call: ${path.value}');
  }
}

ProductSdkComposition _use_native_fixture(Transport transport) =>
    ProductSdkComposition(
      sdk: RudraSdk(
        communication_factory: ({required codecs, required handlers}) =>
            Communication(
              codecs: codecs,
              handlers: handlers,
              transport_registry: TransportRegistry([
                (
                  id: 'isolated-local',
                  default_platform: Platform.operatingSystem,
                  create: (_) => transport,
                ),
              ]),
            ),
      ),
      working_directory: TargetPath('/fixture'),
    );

final class _UnavailableTransport implements Transport {
  _UnavailableTransport([Object? failure])
    : failure = failure ?? StateError('Fixture host is unavailable.');

  final Object failure;
  int attempts = 0;

  @override
  Future<TransportConnection> connect() async {
    attempts++;
    throw failure;
  }

  @override
  Future<TransportListener> listen() async =>
      fail('Expected a client invocation.');
}
