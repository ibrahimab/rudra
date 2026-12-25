import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import 'observation_benchmark.dart'
    show observation_count, warmup_count, benchmark_count;

const _drain_interval = 64;
const _size = 4096;

enum _Scenario { inactive, progress, diagnostics, telemetry, analysis }

/// Isolates actual consumers using fixed models without I/O or traversal.
/// Run with `dart run observation_capabilities_benchmark.dart`.
Future<void> main() async {
  for (final scenario in _Scenario.values) {
    final measured = <int>[];
    for (var index = 0; index < warmup_count + benchmark_count; index++) {
      final time = await _measure(scenario);
      if (index >= warmup_count) measured.add(time);
    }
    measured.sort();
    print(
      '${scenario.name}: ${measured[benchmark_count ~/ 2] / 1000} ms, '
      'process peak RSS ${ProcessInfo.maxRss} bytes',
    );
  }
}

Future<int> _measure(_Scenario scenario) async {
  final entry = FilesystemEntry(
    path: TargetPath('/fixture/file'),
    kind: FilesystemEntryKind.regularFile,
    metadata: FilesystemMetadata(logical_size_bytes: _size),
  );
  final issue = InspectionIssue(
    code: TargetInspectionErrorCode.permissionDenied,
    operation: TargetInspectionOperation.inspect,
    path: entry.path,
    message: 'denied',
  );
  final observation = FilesystemObservation.success(entry);
  final host = RudraInstrumentation();
  final events = host.events;
  final entries = events.publisher<FilesystemEntry>();
  final issues = events.publisher<InspectionIssue>();
  final clock = Stopwatch();
  switch (scenario) {
    case _Scenario.inactive:
      if (entries.has_subscribers) throw StateError('Unexpected demand.');
      clock.start();
      for (var i = 0; i < observation_count; i++) {
        entries.publish(entry);
      }
      clock.stop();
    case _Scenario.progress:
      final source = ProgressSource();
      final execution = source.begin(observations: events);
      clock.start();
      for (var i = 0; i < observation_count; i++) {
        entries.publish(entry);
      }
      clock.stop();
      execution.finish(ExecutionProgressStatus.completed);
      if (source.current.execution!.logical_bytes !=
          observation_count * _size) {
        throw StateError('Progress mismatch.');
      }
      await source.close();
    case _Scenario.diagnostics:
      final source = InspectionDiagnosticsSource(base: entry.path);
      source.begin(execution_id: 1, observations: events);
      if (entries.has_subscribers) throw StateError('Issue routing failed.');
      clock.start();
      for (var i = 0; i < observation_count; i++) {
        issues.publish(issue);
      }
      clock.stop();
      source.finish();
      if (source.current.execution!.records.single.count != observation_count) {
        throw StateError('Diagnostic mismatch.');
      }
      await source.close();
    case _Scenario.telemetry:
      var delivered = 0;
      final subscription = host.telemetry
          .observe<TelemetryFilesystemEntry>()
          .listen((record) {
            if (identical(record.entry, entry)) delivered++;
          });
      clock.start();
      for (var i = 0; i < observation_count; i++) {
        entries.publish(entry);
        // Include mailbox draining without overflowing the 128-record queue.
        if ((i + 1) % _drain_interval == 0) await Future<void>.value();
      }
      await Future<void>.value();
      clock.stop();
      await subscription.cancel();
      if (delivered != observation_count) throw StateError('Live loss.');
    case _Scenario.analysis:
      final analysis = AnalyzerOrchestrator([LargestFilesAnalyzer()]);
      final collect = analysis.collect;
      clock.start();
      for (var i = 0; i < observation_count; i++) {
        final completion = collect(observation);
        if (completion is Future<void>) await completion;
      }
      clock.stop();
      final ranking = analysis
          .finalize()
          .artifacts_of<LargestFilesArtifact>()
          .single;
      if (ranking.files.length != LargestFilesAnalyzer.default_limit) {
        throw StateError('Required collection mismatch.');
      }
  }
  await host.dispose();
  return clock.elapsedMicroseconds;
}
