import 'dart:async';

import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_progress/rudra_progress.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:test/test.dart';

void main() {
  test(
    'typed input, immediate boundaries, elapsed measurements and cancellation',
    () async {
      final events = EventRegistry();
      addTearDown(events.dispose);
      final samples = <ExecutionProgressSnapshot>[];
      events.subscribe<ExecutionProgressSnapshot>(samples.add);
      var now = Duration.zero;
      final source = ProgressSource(
        events: events.publisher<ExecutionProgressSnapshot>(),
        monotonic_now: () => now,
      );
      addTearDown(source.close);
      expect(source.snapshot_interval, const Duration(milliseconds: 250));
      final entries = events.publisher<FilesystemEntry>();
      final issues = events.publisher<InspectionIssue>();
      final execution = source.begin(observations: events);
      await events.drain();
      expect(samples.single.total_observations, 0);
      entries.publish(
        FilesystemEntry(
          path: TargetPath('/base/ok'),
          kind: FilesystemEntryKind.regularFile,
          metadata: FilesystemMetadata(logical_size_bytes: 4096),
        ),
      );
      issues.publish(
        InspectionIssue(
          code: TargetInspectionErrorCode.permissionDenied,
          operation: TargetInspectionOperation.inspect,
          path: TargetPath('/base/private'),
          message: 'denied',
        ),
      );
      expect(samples, hasLength(1));
      now = const Duration(seconds: 1);
      final finishing = execution.finish(ExecutionProgressStatus.cancelled);
      now = const Duration(hours: 1);
      expect(source.retire, throwsStateError);
      await finishing;
      await events.drain();
      expect(samples, hasLength(2));
      final terminal = samples.last;
      expect(terminal, same(source.current.execution));
      expect(terminal.status, ExecutionProgressStatus.cancelled);
      expect(terminal.latest_path!.value, '/base/private');
      expect(terminal.logical_bytes, 4096);
      expect(terminal.inspection_issues, 1);
      expect(terminal.average_observations_per_second, 2);
      expect(entries.has_subscribers, isFalse);
      expect(issues.has_subscribers, isFalse);
    },
  );
  test(
    'queued samples retain the clock and counts at each publication cut',
    () async {
      final events = EventRegistry();
      final samples = <ExecutionProgressSnapshot>[];
      events.subscribe<ExecutionProgressSnapshot>(samples.add);
      var now = Duration.zero;
      late void Function() tick;
      final source = ProgressSource(
        events: events.publisher<ExecutionProgressSnapshot>(),
        monotonic_now: () => now,
        periodic_timer: (interval, callback) {
          final timer = Timer(Duration.zero, () {})..cancel();
          tick = () => callback(timer);
          return timer;
        },
      );
      final execution = source.begin(observations: events);
      final entries = events.publisher<FilesystemEntry>();
      void file(String path) => entries.publish(
        FilesystemEntry(
          path: TargetPath(path),
          kind: FilesystemEntryKind.regularFile,
          metadata: FilesystemMetadata(logical_size_bytes: 32),
        ),
      );
      file('/first');
      now = const Duration(seconds: 1);
      tick();
      file('/second');
      file('/third');
      now = const Duration(seconds: 2);
      final finishing = execution.finish(ExecutionProgressStatus.completed);
      now = const Duration(hours: 2);
      tick();
      await finishing;
      events.retire();
      await events.done;
      expect(samples.map((e) => e.total_observations), [0, 1, 3]);
      expect(samples.map((e) => e.elapsed.inSeconds), [0, 1, 2]);
      expect(samples.last.observations_per_second, 2);
      expect(samples.last.average_observations_per_second, 1.5);
      expect(samples.last.latest_path!.value, '/third');
      expect(samples.last.status, ExecutionProgressStatus.completed);
      await source.close();
    },
  );
}
