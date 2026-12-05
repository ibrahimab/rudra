import 'dart:convert';
import 'dart:io';

import 'package:rudra_cli/rudra_cli.dart';

/// Outcomes shared by acceptance reports and terminal summaries.
///
/// ```dart
/// import 'package:rudra_cli/src/features/acceptance/application/flow_report.dart';
///
/// void main() {
///   final stage = FlowStage('install'); // returns: FlowStage
///   assert(stage.status == FlowStatus.notAttempted); // expected: true
/// }
/// ```
enum FlowStatus {
  /// All checks for the stage or scenario succeeded.
  passed,

  /// A product operation, assertion or runner action failed.
  failed,

  /// An environment or scenario prerequisite prevented progress.
  blocked,

  /// The runner reached a required stage but could not exercise it.
  skipped,

  /// An earlier failure or blocker stopped the run before this stage.
  notAttempted,

  /// The scenario excludes this stage by design.
  notApplicable,

  /// At least one required result is missing, including for a preview.
  incomplete,
}

/// Stops a stage because the native environment cannot support the check.
///
/// ```dart
/// import 'package:rudra_cli/src/features/acceptance/application/flow_report.dart';
///
/// void main() {
///   const failure = FlowBlocked('Intended account is unavailable.'); // returns: FlowBlocked
///   assert(failure.reason.contains('account')); // expected: true
/// }
/// ```
final class FlowBlocked implements Exception {
  /// Captures [reason] for an environmental or prerequisite blocker.
  const FlowBlocked(this.reason);

  /// Diagnostic stored beside the stage outcome.
  final String reason;

  /// Returns the diagnostic wording for this outcome.
  @override
  String toString() => reason;
}

/// Stops a stage whose safety guard prevents execution.
///
/// ```dart
/// import 'package:rudra_cli/src/features/acceptance/application/flow_report.dart';
///
/// void main() {
///   const skipped = FlowSkipped('No disposable installed bundle was supplied.');
///   // returns: FlowSkipped
///   assert(skipped.toString().startsWith('No disposable')); // expected: true
/// }
/// ```
final class FlowSkipped implements Exception {
  /// Captures [reason] for an intentionally unexecuted required stage.
  const FlowSkipped(this.reason);

  /// Diagnostic stored beside the stage outcome.
  final String reason;

  /// Returns the diagnostic wording for this outcome.
  @override
  String toString() => reason;
}

/// Evidence collected for a single acceptance stage.
///
/// ```dart
/// import 'package:rudra_cli/src/features/acceptance/application/flow_report.dart';
///
/// void main() {
///   final stage = FlowStage(
///     'login',
///     not_applicable_reason: 'Excluded by this scenario.',
///   ); // returns: FlowStage
///   assert(stage.status == FlowStatus.notApplicable); // expected: true
///   assert(!stage.is_required); // expected: true
/// }
/// ```
final class FlowStage {
  /// Creates an inactive stage identified by [name].
  ///
  /// [not_applicable_reason] excludes the stage from the selected contract.
  FlowStage(this.name, {String? not_applicable_reason})
    : is_required = not_applicable_reason == null,
      status = not_applicable_reason == null
          ? FlowStatus.notAttempted
          : FlowStatus.notApplicable,
      reason = not_applicable_reason;

  /// Stable report name for this stage.
  final String name;

  /// Whether the selected scenario requires this stage to pass.
  final bool is_required;

  /// Current outcome, updated when the owning report runs the stage.
  FlowStatus status;

  /// Diagnostic for a stage whose result needs explanation.
  String? reason;

  /// Assertions collected in execution order.
  final assertions = <Map<String, Object?>>[];

  /// Owned subprocess arguments, diagnostics, and exit evidence.
  final processes = <Map<String, Object?>>[];

  /// Records [description] and whether it [passed].
  ///
  /// Throws [StateError] after recording a failed assertion.
  void check(String description, bool passed) {
    assertions.add({'description': description, 'passed': passed});
    if (!passed) throw StateError(description);
  }

  /// Returns the fields serialized in the run report.
  Map<String, Object?> to_json() => {
    'name': name,
    'required': is_required,
    'status': status.name,
    'reason': reason,
    'assertions': assertions,
    'processes': processes,
  };
}

/// Owns one acceptance run's terminal summary and durable JSON evidence.
///
/// Example
///
/// A preview with a skipped native installation step writes its evidence and
/// remains incomplete. An authorized finalized run passes only after its
/// required checks succeed.
final class FlowReport {
  /// Creates ordered stages and records the UTC start time.
  ///
  /// [id] identifies the flow and [scenario] identifies the selected contract.
  /// [directory] is the already-created directory for evidence.
  /// [allow_system_changes] distinguishes full acceptance from preview.
  /// [stages] gives execution order and [excluded_stages] gives reasons for
  /// stages outside the scenario. [output] receives terminal summaries.
  FlowReport({
    required this.id,
    required this.scenario,
    required this.directory,
    required this.allow_system_changes,
    required List<String> stages,
    Map<String, String> excluded_stages = const {},
    required this.output,
  }) : stages = {
         for (final name in stages)
           name: FlowStage(name, not_applicable_reason: excluded_stages[name]),
       };

  /// Stable name selected by the development command.
  final String id;

  /// Explicit scenario stored in the machine-readable report.
  final String scenario;

  /// Local run directory containing the report and client fixture.
  final Directory directory;

  /// Whether the caller authorized the native acceptance lifecycle.
  final bool allow_system_changes;

  /// Terminal destination for the concise human-readable summary.
  final StringSink output;

  /// Scenario stages indexed by name in display order.
  final Map<String, FlowStage> stages;

  /// UTC time when the report was created.
  final DateTime started = DateTime.now().toUtc();

  /// Scenario-specific observations, including the initial installation state.
  final details = <String, Object?>{};

  /// Outcome evidence for disposal of the owned foreground host.
  final cleanup = <Map<String, Object?>>[];

  /// Canonical source bundle used as equivalence evidence, once verified.
  String? artifact;

  /// SHA-256 digests keyed by relative file path, with null for directories.
  Map<String, String?>? artifact_entries;

  /// UTC time assigned only when final classification is recorded.
  DateTime? _completed;

  /// Whether a stage failure or blocker prevented later execution.
  bool _stopped = false;

  /// Absolute location of the latest report checkpoint.
  String get path => '${directory.path}/report.json';

  /// Classifies the run from required outcomes and cleanup evidence.
  ///
  /// Only a finalized, authorized run with all its requirements met passes.
  FlowStatus get status {
    final outcomes = stages.values.map((stage) => stage.status).toSet();
    if (outcomes.contains(FlowStatus.failed) ||
        cleanup.any((entry) => entry['status'] == FlowStatus.failed.name)) {
      return FlowStatus.failed;
    }
    if (outcomes.contains(FlowStatus.blocked)) return FlowStatus.blocked;
    if (_completed != null &&
        allow_system_changes &&
        outcomes.contains(FlowStatus.passed) &&
        stages.values.every(
          (stage) => stage.is_required
              ? stage.status == FlowStatus.passed
              : stage.status == FlowStatus.notApplicable,
        )) {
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
    if (stage.status == FlowStatus.notApplicable) {
      output.writeln('NOT APPLICABLE $name — ${stage.reason}');
      return;
    }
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
        'schema_version': 2,
        'flow': id,
        'scenario': scenario,
        'started_at': started.toIso8601String(),
        'completed_at': _completed?.toIso8601String(),
        'operating_system': Platform.operatingSystem,
        'operating_system_version': Platform.operatingSystemVersion,
        'allow_system_changes': allow_system_changes,
        'artifact': artifact,
        'artifact_fingerprints': artifact_entries == null ? null : {'algorithm': 'sha256', 'entries': artifact_entries},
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
