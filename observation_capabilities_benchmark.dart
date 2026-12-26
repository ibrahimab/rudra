import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

import 'observation_benchmark.dart'
    show observation_count, warmup_count, benchmark_count;

const _size = 4096;

enum _Scenario { inactive, progress, diagnostics, telemetry, analysis }

/// Isolates actual consumers using fixed models without I/O or traversal.
/// Run with `dart run observation_capabilities_benchmark.dart`.
Future<void> main() async {
  for (final scenario in _Scenario.values) {
    final production = <int>[];
    final drain = <int>[];
    final measured = <int>[];
    for (var index = 0; index < warmup_count + benchmark_count; index++) {
      final time = await _measure(scenario);
      if (index >= warmup_count) {
        production.add(time.producer);
        drain.add(time.total - time.producer);
        measured.add(time.total);
      }
    }
    production.sort();
    drain.sort();
    measured.sort();
    print(
      '${scenario.name} producer ${production[benchmark_count ~/ 2] / 1000} ms, '
      'drain ${drain[benchmark_count ~/ 2] / 1000} ms, total ${measured[benchmark_count ~/ 2] / 1000} ms, '
      'process peak RSS ${ProcessInfo.maxRss} bytes',
    );
  }
}

Future<({int producer, int total})> _measure(_Scenario scenario) async {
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
  int? production;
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
      production = clock.elapsedMicroseconds;
      await execution.finish(ExecutionProgressStatus.completed);
      clock.stop();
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
      production = clock.elapsedMicroseconds;
      await source.finish();
      clock.stop();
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
      }
      production = clock.elapsedMicroseconds;
      final done = subscription.asFuture<void>();
      await host.telemetry.dispose();
      await done;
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
  return (
    producer: production ?? clock.elapsedMicroseconds,
    total: clock.elapsedMicroseconds,
  );
}
