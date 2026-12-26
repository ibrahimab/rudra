import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../../../../../packages/traversal/test/support/traversal_fixture.dart';
import '../../support/cli_host_fixture.dart';

void main() {
  final base = TargetPath('/base');
  late _Target target;
  late CliHostFixture host;
  setUp(() {
    target = _Target();
    host = CliHostFixture(inspector: target, traversal: target);
  });

  test(
    'receipt windows close during traversal, same-user sessions stay isolated',
    () async {
      await host.using_client((first) async {
        final early = first.telemetry.reporter();
        final full = first.telemetry.reporter();
        final scan = await first.scans.start(base);
        final id = scan.id!;
        final early_report = await early.report();
        expect(early_report.is_complete, isTrue);
        expect(early_report.entries, isEmpty);
        expect((await first.scans.read(id)).status, ScanStatus.running);

        await host.using_client((other) async {
          final rejections = <ScanSnapshot>[];
          final handle = other.events.subscribe<ScanSnapshot>(rejections.add);
          final denied = await other.scans.start(base);
          expect(denied.status, ScanStatus.busy);
          await handle.drain();
          expect(rejections.single, same(denied));
          final foreign = other.telemetry.reporter();
          expect((await other.scans.start(base)).status, ScanStatus.busy);
          await handle.drain();
          expect(rejections, hasLength(2));
          handle.cancel();
          expect((await other.scans.read(id)).status, ScanStatus.unavailable);
          expect((await other.scans.cancel(id)).status, ScanStatus.unavailable);
          expect(
            (await foreign.report()).records<TelemetryFilesystemEntry>(),
            isEmpty,
          );
        });
        target.ready.complete();
        await first.scans.drain_captures();
        final report = await full.report();
        expect(report.is_complete, isTrue);
        expect(
          report.records<TelemetryFilesystemEntry>(execution_id: id),
          hasLength(2),
        );
        expect(report.records<TelemetryScanLifecycle>().map((r) => r.status), [
          ScanStatus.running,
          ScanStatus.completed,
        ]);
        expect(
          report
              .records<TelemetryExecutionSample>()
              .last
              .snapshot
              .total_observations,
          2,
        );
        expect(early_report.entries, isEmpty);
        expect((await first.scans.read(id)).status, ScanStatus.completed);
      });
    },
  );

  test('live-only demand requests samples, later reporter sees only requested wire types', () async {
    await host.using_client((client) async {
      final samples = <TelemetryExecutionSample>[];
      final terminal = Completer<void>();
      final listener = client.telemetry
          .observe<TelemetryExecutionSample>()
          .listen((sample) {
            samples.add(sample);
            if (sample.snapshot.status.is_terminal) terminal.complete();
          });
      expect(ScanCaptureSchema.standard.select(client.telemetry), [
        'rudra.sample.v1',
      ]);
      await client.scans.start(base);
      final later = client.telemetry.reporter();
      target.ready.complete();
      await client.scans.drain_captures();
      await terminal.future;
      await listener.cancel();
      expect(samples.length, greaterThanOrEqualTo(2));
      expect(
        (await later.report()).records<TelemetryFilesystemEntry>(),
        isEmpty,
      );
      expect(
        (await later.report()).records<TelemetryExecutionSample>(),
        samples,
      );
      expect(ScanCaptureSchema.standard.select(client.telemetry), isEmpty);
    });
  });

  test(
    'cancellation is a domain outcome, a complete window remains complete',
    () async {
      await host.using_client((client) async {
        final window = client.telemetry.reporter();
        final scan = await client.scans.start(base);
        await client.scans.cancel(scan.id!);
        target.ready.complete();
        await client.scans.drain_captures();
        final report = await window.report();
        expect(report.is_complete, isTrue);
        expect(
          report.records<TelemetryScanLifecycle>().last.status,
          ScanStatus.cancelled,
        );
        expect((await client.scans.read(scan.id!)).report, isNull);
      });
    },
  );

  test(
    'a replaced session loses its transfer and does not retry the scan',
    () async {
      await host.using_client((client) async {
        final window = client.telemetry.reporter();
        final scan = await client.scans.start(base);
        final replacement = client.reconnect(ConnectionParams(transport: host));
        // Let retirement release the old target without waiting for a poll.
        target.ready.complete();
        await replacement;
        await client.scans.drain_captures();
        expect(
          (await window.report()).failures,
          contains(TelemetryFailure.transport),
        );
        expect(
          (await client.scans.read(scan.id!)).status,
          ScanStatus.unavailable,
        );
        expect(
          target.fixture.calls.where((call) => call.startsWith('establish:')),
          hasLength(1),
        );
      });
    },
  );

  test(
    'replacement scans seal only their own inputs and derived samples',
    () async {
      target.ready.complete();
      await host.using_client((client) async {
        final window = client.telemetry.reporter();
        final first = await client.scans.start(base);
        var current = first;
        while (current.status == ScanStatus.running) {
          current = await client.scans.read(first.id!);
        }
        expect(current.report!.coverage.observed_entries, 2);
        // Replace the scan without joining the first capture.
        final second = await client.scans.start(TargetPath('/base/file'));
        expect(second.id, isNotNull);
        expect(second.id, isNot(first.id));
        await client.scans.drain_captures();
        final report = await window.report();
        expect(report.failures, isEmpty);
        for (final (id, count) in [(first.id!, 2), (second.id!, 1)]) {
          final entries = report.records<TelemetryFilesystemEntry>(
            execution_id: id,
          );
          expect(entries, hasLength(count));
          final samples = report.records<TelemetryExecutionSample>(
            execution_id: id,
          );
          expect(samples.first.snapshot.total_observations, 0);
          expect(
            samples.last.snapshot.status,
            ExecutionProgressStatus.completed,
          );
          expect(samples.last.snapshot.total_observations, count);
          final lifecycle = report.records<TelemetryScanLifecycle>(
            execution_id: id,
          );
          expect(lifecycle.map((r) => r.status), [
            ScanStatus.running,
            ScanStatus.completed,
          ]);
          expect(lifecycle.every((r) => r.scan_id == id), isTrue);
        }
      });
    },
  );

  test('host truncation cannot affect required analytical coverage', () async {
    for (var i = 0; i < 300; i++) {
      target.fixture.entries['/base/$i'] = FilesystemEntryKind.regularFile;
    }
    target.ready.complete();
    await host.using_client((client) async {
      final window = client.telemetry.reporter();
      final scan = await client.scans.start(base);
      await client.scans.drain_captures();
      final report = await window.report();
      expect(report.failures, contains(TelemetryFailure.capacity));
      expect(report.entries, hasLength(256));
      expect(() => FilesystemDataset(report), throwsStateError);
      final final_scan = await client.scans.read(scan.id!);
      expect(final_scan.report!.coverage.observed_entries, 302);
      expect(final_scan.report!.largest_files.missing_logical_size_count, 301);
    });
  });

  test(
    'directory receipt publishes the validated page and individual entries',
    () async {
      await host.using_client((client) async {
        final capture = client.telemetry.reporter();
        final pages = <DirectoryInspectionPage>[];
        final handle = client.events.subscribe<DirectoryInspectionPage>(
          pages.add,
        );
        final listing = await client.filesystem.list(directory: base);
        handle.cancel();
        await handle.done;
        expect(pages.single.entries.single, same(listing.entries.single));
        final report = await capture.report();
        expect(
          report.records<TelemetryDirectoryPage>().single.is_terminal,
          isTrue,
        );
        expect(
          report.records<TelemetryFilesystemEntry>().single.entry,
          same(listing.entries.single),
        );
      });
    },
  );

  test('revocation releases capture without cancelling the scan', () async {
    await host.using_client((client) async {
      final window = client.telemetry.reporter();
      final scan = await client.scans.start(base);
      await window.report();
      await client.scans.drain_captures();
      expect((await client.scans.read(scan.id!)).status, ScanStatus.running);
      target.ready.complete();
      var status = ScanStatus.running;
      while (status == ScanStatus.running) {
        status = (await client.scans.read(scan.id!)).status;
      }
      expect(status, ScanStatus.completed);
    });
  });
}

final class _Target implements TargetTraversal, TargetInspector {
  final ready = Completer<void>();
  final fixture = TraversalFixture({
    '/base': FilesystemEntryKind.directory,
    '/base/file': FilesystemEntryKind.regularFile,
  });

  @override
  TargetPathSemantics get path_semantics => fixture.path_semantics;

  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    await ready.future;
    return fixture.establish_root(path, directory_budget: directory_budget);
  }

  @override
  Future<TargetCapabilities> capabilities_for(TargetPath path) async =>
      throw UnimplementedError();

  @override
  Future<FilesystemEntry> inspect(TargetPath path) async =>
      fixture.observe(path);

  @override
  Stream<TargetPath> list_directory(TargetPath path) =>
      Stream.value(TargetPath('/base/file'));

  @override
  Future<TargetPath> read_symbolic_link(TargetPath path) async =>
      throw UnimplementedError();
}
