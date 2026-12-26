import 'package:rudra_diagnostics/rudra_diagnostics.dart';
import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';
import 'package:test/test.dart';

void main() {
  test(
    'issue-only operational aggregation remains available without debug',
    () async {
      final events = EventRegistry();
      final source = InspectionDiagnosticsSource(
        base: TargetPath('/base'),
        maximum_locations: 1,
      );
      addTearDown(events.dispose);
      addTearDown(source.close);
      final issues = events.publisher<InspectionIssue>();
      source.begin(execution_id: 1, observations: events);
      expect(source.current.execution!.is_final, isFalse);
      expect(source.current.execution!.count, 0);
      expect(events.publisher<FilesystemEntry>().has_subscribers, isFalse);
      InspectionIssue denied(String path) => InspectionIssue(
        code: TargetInspectionErrorCode.permissionDenied,
        operation: TargetInspectionOperation.inspect,
        path: TargetPath(path),
        message: 'denied',
      );
      issues.publish(denied('/base/a'));
      final details = <InspectionIssue>[];
      final debug = DebugObservation(events)
        ..listen<InspectionIssue>(details.add);
      issues.publish(denied('/base/b'));
      debug.dispose();
      issues.publish(denied('/base/a'));
      await source.finish();
      await events.drain();
      expect(details.single.path.value, '/base/b');
      expect(source.current.execution!.is_final, isTrue);
      expect(source.current.execution!.records.single.count, 2);
      expect(source.total_issues, 3);
      expect(source.current.execution!.omitted, 1);
      expect(source.current.execution!.total_issues, 3);
      expect(issues.has_subscribers, isFalse);
    },
  );
}
