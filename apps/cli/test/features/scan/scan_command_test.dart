import 'dart:async';
import 'dart:io';

import 'package:rudra_cli/rudra_cli_composition.dart';
import 'package:rudra_cli/src/core/cli/rudra_exit_code.dart';
import 'package:rudra_cli/src/features/explorer/terminal/dart_explorer_terminal_host.dart';
import 'package:rudra_cli/src/features/explorer/terminal/explorer_terminal_device.dart';
import 'package:rudra_cli/src/features/host/access/host_access_setup.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:test/test.dart';

import '../../support/cli_host_fixture.dart';

/// Runs product admission, host scanning and the actual keyboard/rendering flow.
void main() {
  test('product scan rejects invalid arguments before connecting', () async {
    final errors = StringBuffer();
    final cli = compose_cli(output: StringBuffer(), error_output: errors);
    expect(cli.command_names, contains('scan'));
    expect(
      await cli.run(['scan', 'relative']),
      RudraExitCode.invalid_usage.value,
    );
    expect(errors.toString(), contains('absolute'));
  });

  group('connected macOS scan fixtures', skip: !Platform.isMacOS, () {
    late Directory temporary;
    late Directory scope;
    late File large;
    late File medium;
    late File small;
    late MacOsTargetInspector inspector;
    late _FixtureMutation mutation;
    late CliHostFixture host;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp('rudra-scan-');
      final canonical = await temporary.resolveSymbolicLinks();
      scope = await Directory('$canonical/scope').create();
      large = File('${scope.path}/sparse.bin');
      final sparse = await large.open(mode: FileMode.writeOnly);
      try {
        await sparse.truncate(128 * 1024 * 1024);
      } finally {
        await sparse.close();
      }
      medium = await File('${scope.path}/middle\x1B[31m')
          .writeAsString('medium');
      small = await File('${scope.path}/small').writeAsString('x');
      inspector = MacOsTargetInspector();
      mutation = _FixtureMutation(inspector, [large, medium, small]);
      host = CliHostFixture(
        inspector: inspector,
        traversal: MacOsTargetTraversal(),
        prune_mutation: mutation,
      );
    });

    tearDown(() async {
      await temporary.delete(recursive: true);
    });

    test('redirected scan is plain text, distinguishes sizes and leaves workflow untouched', () async {
      final sink = StringBuffer();
      final errors = StringBuffer();
      final cli = compose_cli(
        sdk_composition: host.composition(),
        output: sink,
        error_output: errors,
      );
      expect(
        await cli.run(['scan', scope.path]),
        RudraExitCode.success.value,
        reason: '$errors',
      );
      final display = sink.toString();
      expect(display, contains('Traversal coverage'));
      expect(display, contains('Analytical completeness'));
      expect(display, contains('Logical 134217728 B   Allocated 0 B'));
      expect(display, contains(r'middle\u{1B}[31m'));
      expect(display, isNot(contains('\x1B')));
      expect(mutation.attempted, isEmpty);
      expect(await host.current(), isNull);
    });

    test('whole-home setup defers scanning once and the next invocation scans normally', () async {
      await Directory('${scope.path}/Library').create();
      final output = StringBuffer();
      var launches = 0;
      final access = HostAccessSetup(
        resolve_home: () async => scope.path,
        is_interactive: () => true,
        confirm: (_) async => true,
        open_settings: () async {
          launches++;
          return true;
        },
        installed_app: '/Library/Application Support/Rudra.app',
        output: output,
      );

      final first = compose_cli(
        sdk_composition: host.composition(),
        output: output,
        access_setup: access,
      );
      expect(
        await first.run(['scan', scope.path]),
        RudraExitCode.inspection_incomplete.value,
      );
      expect(output.toString(), contains('Scan deferred'));
      expect(output.toString(), isNot(contains('LARGEST FILES AT SCAN TIME')));

      final second = compose_cli(
        sdk_composition: host.composition(),
        output: output,
        access_setup: access,
      );
      expect(
        await second.run(['scan', scope.path]),
        RudraExitCode.success.value,
      );
      expect(output.toString(), contains('LARGEST FILES AT SCAN TIME'));
      expect(launches, 1);
    });

    test('host owns the admitted report, even across clients with the same OS identity', () async {
      await host.using_client((first) async {
        final accepted = await first.scans.start(TargetPath(scope.path));
        expect(accepted.id, isNotNull);
        await host.using_client((other) async {
          expect(
            (await other.scans.start(TargetPath(scope.path))).status,
            ScanStatus.busy,
          );
          expect(
            (await other.scans.read(accepted.id!)).status,
            ScanStatus.unavailable,
          );
          expect(
            (await other.scans.cancel(accepted.id!)).status,
            ScanStatus.unavailable,
          );
        });
        var result = accepted;
        while (result.status == ScanStatus.running) {
          result = await first.scans.read(accepted.id!);
        }
        expect(result.report!.largest_files.files.first.path.value, large.path);
        expect(result.report!.target_id, host.target_id);
      });
      expect(mutation.attempted, isEmpty);
    });

    test('missing scan root produces a typed inspection failure', () async {
      final sink = StringBuffer();
      final errors = StringBuffer();
      final cli = compose_cli(
        sdk_composition: host.composition(),
        output: sink,
        error_output: errors,
      );
      expect(
        await cli.run(['scan', '${scope.path}/absent']),
        RudraExitCode.inspection_incomplete.value,
        reason: '$sink\n$errors',
      );
      expect(errors.toString(), contains('notFound'));
      expect(sink.toString(), isNot(contains('LARGEST FILES AT SCAN TIME')));
    });

    test('inaccessible subdirectory retains separate coverage and analytical completeness', () async {
      final private = await Directory('${scope.path}/inaccessible').create();
      expect(
        (await Process.run('/bin/chmod', ['000', private.path])).exitCode,
        0,
      );
      try {
        final sink = StringBuffer();
        final errors = StringBuffer();
        final cli = compose_cli(
          sdk_composition: host.composition(),
          output: sink,
          error_output: errors,
          access_setup: HostAccessSetup(
            resolve_home: () async => null,
            is_interactive: () => false,
            confirm: (_) async => fail('Redirected scans must not prompt.'),
            open_settings: () async =>
                fail('Redirected scans must not open settings.'),
            installed_app: '/Library/Application Support/Rudra.app',
            output: sink,
          ),
        );
        expect(
          await cli.run(['scan', scope.path]),
          RudraExitCode.inspection_incomplete.value,
          reason: '$sink\n$errors',
        );
        expect(
          sink.toString(),
          matches(RegExp(r'Traversal coverage +INCOMPLETE')),
        );
        expect(
          sink.toString(),
          matches(RegExp(r'Analytical completeness +COMPLETE')),
        );
        expect(sink.toString(), contains('permissionDenied'));
        expect(errors.toString(), contains('rudra host access'));
        expect(sink.toString(), contains(large.path));
      } finally {
        expect(
          (await Process.run('/bin/chmod', ['700', private.path])).exitCode,
          0,
        );
      }
    });

    test('cancel review returns without mutation and restores modes', () async {
      final device = _Terminal();
      final output = StringBuffer();
      final cli = compose_cli(
        sdk_composition: host.composition(),
        output: output,
        error_output: StringBuffer(),
        scan_terminal_host_factory: () =>
            DartExplorerTerminalHost(device: device),
      );
      final running = cli.run(['scan', scope.path]);
      await device.see('Space Select');
      device.keys(' p');
      await device.see('Review permanent removal');
      expect(device.output.toString(), contains('sparse.bin'));
      device.keys('n');
      await device.see('Space Select', after: 'Review permanent removal');
      device.keys('q');
      expect(await running, RudraExitCode.success.value);
      expect(mutation.attempted, isEmpty);
      expect(await large.exists(), isTrue);
      device.assert_restored();
    });

    test(
      'navigation, multiple marks, full paged review and sparse-file outcome',
      () async {
        final device = _Terminal(rows: 8, columns: 45);
        final output = StringBuffer();
        final errors = StringBuffer();
        final cli = compose_cli(
          sdk_composition: host.composition(),
          output: output,
          error_output: errors,
          scan_terminal_host_factory: () =>
              DartExplorerTerminalHost(device: device),
        );
        final running = cli.run(['scan', scope.path]);
        await device.see('Space Select');

        // Select all three, then navigate Up and deselect the middle file.
        device.keys(' \x1b[B \x1b[B \x1b[A p');
        await device.see('Review permanent removal');
        device.keys('y');
        await Future<void>.delayed(const Duration(milliseconds: 25));
        expect(mutation.attempted, isEmpty);

        // Proceed through each page so the complete exact paths were displayed.
        for (
          var page = 0;
          page < 12 && !device.last_frame.contains('Y Permanently');
          page++
        ) {
          final position = device.output.length;
          device.keys('\x1b[B');
          await device.see('Review permanent removal', offset: position);
        }
        expect(device.last_frame, contains('Y Permanently remove'));
        device.keys('y');

        expect(await running, RudraExitCode.success.value, reason: '$errors');
        expect(mutation.attempted, [large.path, small.path]);
        expect(await large.exists(), isFalse);
        expect(await small.exists(), isFalse);
        expect(await medium.exists(), isTrue);
        expect(output.toString(), contains('LARGEST FILES AT SCAN TIME'));
        expect(output.toString(), contains('REMOVED  "${large.path}"'));
        expect(output.toString(), contains('REMOVED  "${small.path}"'));
        expect(output.toString(), isNot(contains('REMOVED  "${medium.path}')));
        device.assert_restored();

        final id = RegExp(r'Execution ID +([\w-]+)')
            .firstMatch(output.toString())!
            .group(1)!;
        await host.using_client((sdk) async {
          final result = (await sdk.pruning.read(id))!;
          expect(result.files.map((file) => file.status), [
            PruneFileStatus.removed,
            PruneFileStatus.removed,
          ]);
          expect((await sdk.read_state()).workflows.current_workflow, isNull);
        });
      },
    );

    test(
      'unavailable operation-boundary safeguard is recorded and shown',
      () async {
        mutation.supports_identity_bound_removal = false;
        final device = _Terminal();
        final output = StringBuffer();
        final cli = compose_cli(
          sdk_composition: host.composition(),
          output: output,
          error_output: StringBuffer(),
          scan_terminal_host_factory: () =>
              DartExplorerTerminalHost(device: device),
        );
        final running = cli.run(['scan', scope.path]);
        await device.see('Space Select');
        device.keys(' p');
        await device.see('Y Permanently remove');
        device.keys('y');
        expect(await running, RudraExitCode.prune_incomplete.value);
        expect(output.toString(), contains('BLOCKED  "${large.path}"'));
        expect(
          output.toString(),
          contains('guarantee removal of the exact reviewed file'),
        );
        expect(mutation.attempted, isEmpty);
        expect(await large.exists(), isTrue);
        device.assert_restored();
      },
    );

    test(
      'terminal interruption restores resources without confirmation',
      () async {
        final device = _Terminal();
        final cli = compose_cli(
          sdk_composition: host.composition(),
          output: StringBuffer(),
          error_output: StringBuffer(),
          scan_terminal_host_factory: () =>
              DartExplorerTerminalHost(device: device),
        );
        final running = cli.run(['scan', scope.path]);
        await device.see('Space Select');
        device.signal.add(ExplorerTerminalSignal.interrupt);
        expect(await running, RudraExitCode.software_error.value);
        expect(mutation.attempted, isEmpty);
        device.assert_restored();
      },
    );
  });
}

/// Gives the real terminal owner a memory-only device and byte source.
final class _Terminal implements ExplorerTerminalDevice {
  /// Creates a terminal with customizable viewport dimensions.
  _Terminal({this.rows = 22, this.columns = 95}) {
    addTearDown(() async {
      await input.close();
      await signal.close();
    });
  }

  @override
  final int rows;
  @override
  final int columns;
  @override
  bool echo_mode = true;
  @override
  bool line_mode = true;
  @override
  bool get has_input_terminal => true;
  @override
  bool get has_output_terminal => true;
  @override
  bool get supports_ansi => true;
  @override
  final StringBuffer output = StringBuffer();

  /// Simulated native input stream.
  final input = StreamController<List<int>>.broadcast();

  /// Simulated catchable signal source.
  final signal = StreamController<ExplorerTerminalSignal>.broadcast();

  @override
  Stream<List<int>> get input_bytes => input.stream;
  @override
  Stream<ExplorerTerminalSignal> get signals => signal.stream;

  /// Feeds actual key bytes through the shared decoder.
  void keys(String input_keys) => input.add(input_keys.codeUnits);

  /// Most recent alternate-screen frame.
  String get last_frame => output.toString().split('\x1b[H').last;

  /// Waits for the requested frame bytes with a bounded test deadline.
  Future<void> see(String text, {String? after, int offset = 0}) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(seconds: 5)) {
      final rendered = output.toString().substring(offset);
      final start = after == null ? -1 : rendered.lastIndexOf(after);
      if (rendered.indexOf(text, start < 0 ? 0 : start) >= 0 &&
          (after == null || start >= 0))
        return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('Could not see $text in terminal output: $output');
  }

  /// Checks that terminal modes, alternate screen and input are restored.
  void assert_restored() {
    expect(echo_mode && line_mode, isTrue);
    expect(output.toString(), contains('\x1b[?1049l'));
    expect(output.toString(), contains('\x1b[?25h'));
    expect(input.hasListener || signal.hasListener, isFalse);
  }
}

/// Test-only adapter admitting exactly the disposable files owned by this test.
///
/// No unrelated process operates on the fixture namespace. This adapter does
/// not establish the operation-boundary guarantee required in production.
final class _FixtureMutation implements PruneMutation {
  /// Remembers exact fixture paths eligible for the test-owned removal.
  _FixtureMutation(this.inspector, Iterable<File> owned)
    : _owned = {for (final file in owned) file.path: file};

  /// Native read-only observer used for test evidence.
  final MacOsTargetInspector inspector;

  /// Exact list of disposable files created by the test.
  final Map<String, File> _owned;

  /// Removal calls requested by the real connected gatekeeper.
  final attempted = <String>[];

  @override
  bool supports_identity_bound_removal = true;

  @override
  Future<PruneCheck> inspect(TargetPath path) async {
    if (!_owned.containsKey(path.value))
      return const PruneCheck(issue: PruneIssue.unverifiable);
    return PruneCheck(
      current: await inspector.inspect_without_following_links(path),
    );
  }

  @override
  Future<PruneFileOutcome> remove(FilesystemEntry reviewed) async {
    final file = _owned[reviewed.path.value]!;
    attempted.add(file.path);
    await file.delete();
    return const PruneFileOutcome(status: PruneFileStatus.removed);
  }
}
