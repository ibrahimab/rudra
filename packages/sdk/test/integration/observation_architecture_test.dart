import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../../../traversal/test/support/traversal_fixture.dart';

void main() {
  final base = TargetPath('/base');
  late TraversalFixture target;
  late RudraInstrumentation runtime;
  setUp(() {
    target = TraversalFixture(
      {
        '/base': FilesystemEntryKind.directory,
        '/base/file': FilesystemEntryKind.regularFile,
        '/base/private': FilesystemEntryKind.directory,
      },
      inspection_failures: {
        '/base/private': TargetInspectionErrorCode.permissionDenied,
      },
    );
    runtime = RudraInstrumentation();
    addTearDown(runtime.dispose);
  });

  Future<ScanSnapshot> run({bool progress = true}) async {
    final application = ScanApplication(
      target_id: 'fixture',
      filesystem: FilesystemCapabilities(target: target),
      instrumentation: runtime,
      measure_progress: progress,
    );
    addTearDown(application.close);
    final owner = Object();
    final result = await application.start(base, owner);
    var current = result;
    while (current.status == ScanStatus.running) {
      await Future<void>.delayed(Duration.zero);
      current = application.read(result.id!, owner);
    }
    await application.observations_done(result.id!, owner);
    await runtime.events.drain();
    return application.read(result.id!, owner);
  }

  test(
    'optional progress and collection absent, issue and coverage survive',
    () async {
      final result = await run(progress: false);
      expect(result.progress.execution, isNull);
      expect(result.status, ScanStatus.completed);
      expect(result.report!.coverage.issue_count, 1);
      expect(result.diagnostics.execution!.count, 1);
      expect(result.report!.largest_files.missing_logical_size_count, 1);
      expect(runtime.telemetry.is_observed, isFalse);
    },
  );

  test(
    'bounded capture cannot suppress required analysis or derived samples',
    () async {
      final early = runtime.telemetry.reporter(capacity: 1);
      final all = runtime.telemetry.reporter();
      final samples = <ExecutionProgressSnapshot>[];
      final issues = <InspectionIssue>[];
      runtime.events.subscribe<ExecutionProgressSnapshot>(samples.add);
      runtime.events.subscribe<InspectionIssue>(issues.add);
      runtime.events.subscribe<FilesystemEntry>(
        (_) => throw StateError('optional'),
      );
      final result = await run();
      expect(result.status, ScanStatus.completed);
      expect(result.report!.largest_files.missing_logical_size_count, 1);
      final truncated = await early.report();
      expect(truncated.failures, {TelemetryFailure.capacity});
      expect(() => FilesystemDataset(truncated), throwsStateError);
      final report = await all.report();
      expect(report.is_complete, isTrue);
      expect(
        report.records<TelemetryExecutionSample>().map((r) => r.snapshot),
        samples,
      );
      expect(samples.last, same(result.progress.execution));
      expect(samples.last.total_observations, 3);
      expect(report.records<TelemetryFilesystemEntry>(), hasLength(2));
      expect(
        report.records<TelemetryInspectionIssue>().single.issue,
        same(issues.single),
      );
      expect(
        report.records<TelemetryTraversalResult>().single.complete,
        isFalse,
      );
      expect(report.records<TelemetryScanLifecycle>().map((r) => r.status), [
        ScanStatus.running,
        ScanStatus.completed,
      ]);
      final data = FilesystemDataset(report);
      for (final limit in [1, 10]) {
        final replay = await data.analyze([LargestFilesAnalyzer(limit: limit)]);
        expect(
          replay
              .artifacts_of<LargestFilesArtifact>()
              .single
              .missing_logical_size_count,
          1,
        );
      }
      expect(
        target.calls.where((call) => call.startsWith('establish:')),
        hasLength(1),
      );
    },
  );

  test(
    'blocked host observers outlive independent scans and shutdown',
    () async {
      final application = ScanApplication(
        target_id: 'fixture',
        filesystem: FilesystemCapabilities(target: target),
        instrumentation: runtime,
      );
      final owner = Object();
      final started = Completer<void>();
      final release = Completer<void>();
      final seen = <String>[];
      final handle = runtime.events.subscribe<FilesystemEntry>((entry) async {
        if (!started.isCompleted) {
          started.complete();
          await release.future;
        }
        seen.add(entry.path.value);
      });
      final first = EventRegistry();
      final second = EventRegistry();
      final old = <String>[];
      final fresh = <String>[];
      first.subscribe<FilesystemEntry>((entry) => old.add(entry.path.value));
      second.subscribe<FilesystemEntry>((entry) => fresh.add(entry.path.value));
      final admitted = await application.start(
        base,
        owner,
        session_events: first,
      );
      final id = admitted.id!;
      expect(
        () => application.observations_done(id, Object()),
        throwsStateError,
      );
      await started.future;
      while (application.read(id, owner).status == ScanStatus.running) {
        await Future<void>.delayed(Duration.zero);
      }
      expect(application.read(id, owner).report!.coverage.observed_entries, 2);
      first.retire();
      final next = await application.start(
        TargetPath('/base/file'),
        owner,
        session_events: second,
      );
      await application.observations_done(next.id!, owner);
      final latest = application.read(next.id!, owner);
      expect(latest.progress.execution!.total_observations, 1);
      expect(latest.diagnostics.execution!.total_issues, 0);
      expect(latest.observations_pending, isFalse);
      expect(application.read(id, owner).status, ScanStatus.unavailable);
      second.retire();
      await Future.wait([first.done, second.done]);
      expect(old, ['/base', '/base/file']);
      expect(fresh, ['/base/file']);
      await application.close();
      await runtime.dispose();
      expect(application.resources_released, isTrue);
      expect(seen, isEmpty);
      release.complete();
      await handle.done;
      await runtime.events.done;
      expect(seen, [...old, ...fresh]);
    },
  );

  test('a requested ranking waits for required asynchronous input', () async {
    final filesystem = FilesystemCapabilities(target: target);
    final scope = filesystem.tree_shaking.shake(
      filesystem.scope.entire(base: base),
    );
    final started = Completer<void>();
    final gate = Completer<void>();
    var consumed = 0;
    var complete = false;
    final result = analyze_filesystem_scope(
      filesystem,
      scope,
      consumers: [
        (_) async {
          if (!started.isCompleted) started.complete();
          await gate.future;
          consumed++;
        },
      ],
    ).whenComplete(() => complete = true);
    await started.future;
    expect(complete, isFalse);
    expect(consumed, 0);
    gate.complete();
    final finished = await result;
    expect(consumed, 3);
    expect(
      finished.report!
          .artifacts_of<LargestFilesArtifact>()
          .single
          .missing_logical_size_count,
      1,
    );
    expect(target.root_disposal_attempted, isTrue);
  });

  test('measurement startup failure cannot veto the required result', () async {
    final application = ScanApplication(
      target_id: 'fixture',
      filesystem: FilesystemCapabilities(target: target),
      instrumentation: runtime,
    );
    addTearDown(application.close);
    final owner = Object();
    final unavailable = StateError('sampling unavailable');
    final accepted = await runZoned(
      () => application.start(base, owner),
      zoneSpecification: ZoneSpecification(
        createPeriodicTimer: (_, _, _, _, _) => throw unavailable,
      ),
    );
    await expectLater(
      application.observations_done(accepted.id!, owner),
      throwsA(same(unavailable)),
    );
    final terminal = application.read(accepted.id!, owner);
    expect(terminal.status, ScanStatus.completed);
    expect(terminal.progress.execution, isNull);
    expect(terminal.diagnostics.execution, isNull);
    expect(terminal.report!.coverage.observed_entries, 2);
    expect(terminal.report!.largest_files.missing_logical_size_count, 1);
  });

  test('omitted issue totals survive the scan snapshot codec', () async {
    final failures = <String, TargetInspectionErrorCode>{};
    final entries = {'/base': FilesystemEntryKind.directory};
    for (var index = 0; index < 40; index++) {
      entries['/base/$index'] = FilesystemEntryKind.directory;
      failures['/base/$index'] = TargetInspectionErrorCode.permissionDenied;
    }
    target = TraversalFixture(entries, inspection_failures: failures);
    final result = await run(progress: false);
    const codec = InspectionDiagnosticsStateCodec();
    final snapshot = codec.decode(codec.encode(result.diagnostics)).execution!;
    expect(snapshot.count, 32);
    expect(snapshot.omitted, 8);
    expect(snapshot.total_issues, result.report!.coverage.issue_count);
  });

  test(
    'failed required collection propagates unchanged after resource release',
    () async {
      final filesystem = FilesystemCapabilities(target: target);
      final scope = filesystem.tree_shaking.shake(
        filesystem.scope.entire(base: base),
      );
      final error = StateError('required');
      await expectLater(
        analyze_filesystem_scope(
          filesystem,
          scope,
          events: runtime.events,
          consumers: [(_) async => throw error],
        ),
        throwsA(same(error)),
      );
      expect(target.root_disposal_attempted, isTrue);
    },
  );

  test('cancellation drains resources and suppresses ranking', () async {
    final filesystem = FilesystemCapabilities(target: target);
    final scope = filesystem.tree_shaking.shake(
      filesystem.scope.entire(base: base),
    );
    final cancellation = TraversalCancellation();
    final result = await analyze_filesystem_scope(
      filesystem,
      scope,
      cancellation: cancellation,
      consumers: [(_) => cancellation.request()],
    );
    expect(result.traversal.status, TraversalStatus.cancelled);
    expect(target.root_disposal_attempted, isTrue);
    expect(result.report, isNull);
  });
}
