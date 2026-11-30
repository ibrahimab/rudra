import 'dart:convert';
import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';

/// Outcomes shared by acceptance reports and terminal summaries.
enum FlowStatus { passed, failed, blocked, skipped, notAttempted, incomplete }

/// Stops a stage because the native environment cannot support the check.
final class FlowBlocked implements Exception {
  const FlowBlocked(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// Stops a stage whose safety guard prevents execution.
final class FlowSkipped implements Exception {
  const FlowSkipped(this.reason);
  final String reason;
  @override
  String toString() => reason;
}

/// Evidence collected for a single acceptance stage.
final class FlowStage {
  FlowStage(this.name);

  final String name;
  FlowStatus status = FlowStatus.notAttempted;
  String? reason;
  final assertions = <Map<String, Object?>>[];
  final processes = <Map<String, Object?>>[];

  void check(String description, bool passed) {
    assertions.add({'description': description, 'passed': passed});
    if (!passed) throw StateError(description);
  }

  Map<String, Object?> to_json() => {
    'name': name,
    'status': status.name,
    'reason': reason,
    'assertions': assertions,
    'processes': processes,
  };
}

/// Owns one acceptance run's terminal summary and durable JSON evidence.
final class FlowReport {
  FlowReport({
    required this.id,
    required this.directory,
    required this.allow_system_changes,
    required List<String> stages,
    required this.output,
  }) : stages = {for (final name in stages) name: FlowStage(name)};

  final String id;
  final Directory directory;
  final bool allow_system_changes;
  final StringSink output;
  final Map<String, FlowStage> stages;
  final DateTime started = DateTime.now().toUtc();
  final details = <String, Object?>{};
  final cleanup = <Map<String, Object?>>[];
  String? artifact;
  DateTime? _completed;
  bool _stopped = false;

  String get path => '${directory.path}/report.json';

  FlowStatus get status {
    final outcomes = stages.values.map((stage) => stage.status).toSet();
    if (outcomes.contains(FlowStatus.failed) ||
        cleanup.any((entry) => entry['status'] == FlowStatus.failed.name)) {
      return FlowStatus.failed;
    }
    if (outcomes.contains(FlowStatus.blocked)) return FlowStatus.blocked;
    if (_completed != null &&
        allow_system_changes &&
        outcomes.length == 1 &&
        outcomes.single == FlowStatus.passed) {
      return FlowStatus.passed;
    }
    return FlowStatus.incomplete;
  }

  /// Runs one stage, halting later work on a blocker or assertion failure.
  ///
  /// A deliberate skip is recorded and allows later independent checks.
  Future<void> stage(String name, Future<void> Function(FlowStage) run) async {
    if (_stopped) return;
    final stage = stages[name]!;
    try {
      await run(stage);
      stage.status = FlowStatus.passed;
    } on FlowSkipped catch (error) {
      stage.status = FlowStatus.skipped;
      stage.reason = error.reason;
    } on FlowBlocked catch (error) {
      stage.status = FlowStatus.blocked;
      stage.reason = error.reason;
      _stopped = true;
    } catch (error) {
      stage.status = FlowStatus.failed;
      stage.reason = error.toString();
      _stopped = true;
    }
    output.writeln(
      '${stage.status.name.toUpperCase()} $name'
      '${stage.reason == null ? '' : ' — ${stage.reason}'}',
    );
    await save();
  }

  /// Writes a complete JSON document via an atomic rename.
  Future<void> save() async {
    final pending = File('$path.tmp');
    await pending.writeAsString(
      '${const JsonEncoder.withIndent('  ').convert({
        'schema_version': 1,
        'flow': id,
        'started_at': started.toIso8601String(),
        'completed_at': _completed?.toIso8601String(),
        'operating_system': Platform.operatingSystem,
        'operating_system_version': Platform.operatingSystemVersion,
        'allow_system_changes': allow_system_changes,
        'artifact': artifact,
        'details': details,
        'stages': stages.values.map((stage) => stage.to_json()).toList(),
        'environmental_blockers': [
          for (final stage in stages.values)
            if (stage.status == FlowStatus.blocked) {'stage': stage.name, 'reason': stage.reason},
        ],
        'cleanup': cleanup,
        'status': status.name,
      })}\n',
    );
    await pending.rename(path);
  }

  /// Finalizes the evidence and returns a nonzero status for incomplete runs.
  Future<int> finish() async {
    final stopped = stages.values
        .where(
          (stage) =>
              stage.status == FlowStatus.blocked ||
              stage.status == FlowStatus.failed,
        )
        .firstOrNull;
    for (final stage in stages.values) {
      if (stage.status == FlowStatus.notAttempted) {
        stage.reason =
            'Stopped after ${stopped?.name ?? 'an interrupted run'}.';
        output.writeln('NOT ATTEMPTED ${stage.name}');
      }
    }
    _completed = DateTime.now().toUtc();
    await save();
    output.writeln('Acceptance ${status.name}. Report at $path');
    return switch (status) {
      FlowStatus.passed => RudraExitCode.success.value,
      FlowStatus.failed => RudraExitCode.software_error.value,
      _ => RudraExitCode.configuration_error.value,
    };
  }
}
