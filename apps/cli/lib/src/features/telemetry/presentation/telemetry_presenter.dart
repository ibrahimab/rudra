import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/helpers/byte_size_formatter.dart';
import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_widget.dart';

import '../../diagnostics/presentation/inspection_diagnostics_presenter.dart';
import 'telemetry_view_model.dart';

/// Converts authoritative telemetry snapshots into terminal presentation.
///
/// The presenter owns display formatting, not measurement or lifecycle
/// decisions.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   source.begin();
///   final snapshot = source.current.execution!;
///   final model = const TelemetryPresenter().present(
///     snapshot,
///     animation_phase: 0,
///   ); // returns: TelemetryViewModel
///   assert(model.is_active == snapshot.is_active);
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryPresenter {
  /// Creates a stateless telemetry presenter.
  ///
  /// Presentation uses backend-independent formatting capabilities
  /// and performs no terminal writes.
  /// [diagnostic_path_semantics] supplies the target's lexical semantics
  /// when diagnostic state is available.
  const TelemetryPresenter({this.diagnostic_path_semantics});

  /// Target path semantics, or null for telemetry-only composition.
  final TargetPathSemantics? diagnostic_path_semantics;

  /// Converts [snapshot] to an immutable presentation model.
  ///
  /// [animation_phase] supplies the nonnegative animation step index.
  /// It controls the activity indicator independently of measured progress.
  /// [diagnostics] supplies independently sampled facts for this execution.
  /// The live issue count uses that snapshot when available, unless
  /// [diagnostics_are_sampled] indicates that it retains a bounded subset.
  /// Sampled presentations label the diagnostic locations accordingly.
  /// Throws [ArgumentError] for a negative phase or mismatched identities.
  /// Throws [StateError] if diagnostics lack target path semantics.
  ///
  /// Active presentation uses the latest interval throughput.
  /// Terminal presentation uses the execution-wide average.
  ///
  /// Returns presentation data without modifying the SDK snapshot.
  TelemetryViewModel present(
    ExecutionTelemetrySnapshot snapshot, {
    required int animation_phase,
    InspectionDiagnosticsSnapshot? diagnostics,
    bool diagnostics_are_sampled = false,
  }) {
    final active = snapshot.is_active;

    if (diagnostics != null &&
        diagnostics.execution_id != snapshot.execution_id) {
      throw ArgumentError('Telemetry and diagnostics identities differ.');
    }

    // Use one diagnostic sample for both live counts and explanations.
    // Terminal measurements retain their original telemetry semantics.
    final inspection_issues =
        active && diagnostics != null && !diagnostics_are_sampled
        ? diagnostics.count
        : snapshot.inspection_issues;

    // Live activity reflects the latest measurement interval.
    // Terminal summaries describe throughput over the entire execution.
    final rate = active
        ? snapshot.observations_per_second
        : snapshot.average_observations_per_second;

    final rate_label = rate?.toStringAsFixed(0) ?? 'unknown';

    final elapsed_seconds =
        snapshot.elapsed.inMicroseconds / Duration.microsecondsPerSecond;

    final show_sample_notice =
        active &&
        diagnostics_are_sampled &&
        diagnostics != null &&
        diagnostics.count < snapshot.inspection_issues;

    return TelemetryViewModel(
      status: snapshot.status.name.toUpperCase(),
      status_role: switch (snapshot.status) {
        ExecutionTelemetryStatus.active => TerminalRole.path,
        ExecutionTelemetryStatus.completed => TerminalRole.regular_file,
        ExecutionTelemetryStatus.cancelled => TerminalRole.warning,
        ExecutionTelemetryStatus.failed => TerminalRole.error,
      },
      is_active: active,
      animation_phase: animation_phase,
      measurements: [
        TerminalLine('Observed entries: ${snapshot.observed_entries}'),
        TerminalLine('Regular files: ${snapshot.regular_files}'),
        TerminalLine('Directories observed: ${snapshot.directories}'),
        TerminalLine('Other entries: ${snapshot.other_entries}'),
        TerminalLine(
          'Logical bytes observed: '
          '${ByteSizeFormatter.format(snapshot.logical_bytes)}',
        ),
        TerminalLine('Known logical sizes: ${snapshot.known_logical_sizes}'),
        TerminalLine(
          'Missing logical sizes: ${snapshot.missing_logical_sizes}',
          role: snapshot.missing_logical_sizes == 0
              ? TerminalRole.text
              : TerminalRole.warning,
        ),
        TerminalLine(
          'Inspection issues: $inspection_issues',
          role: inspection_issues == 0
              ? TerminalRole.text
              : TerminalRole.warning,
        ),
        TerminalLine('Elapsed: ${elapsed_seconds.toStringAsFixed(3)} s'),
        TerminalLine(
          '${active ? 'Observations/sec' : 'Average observations/sec'}: '
          '$rate_label',
        ),
      ],

      // Diagnostic explanations belong to live presentation.
      // The existing traversal report provides permanent coverage diagnostics.
      inspection_diagnostics: active
          ? [
              ..._present_diagnostics(
                diagnostics,
                row_budget:
                    TelemetryViewModel.inspection_diagnostic_rows -
                    (show_sample_notice ? 1 : 0),
              ),
              if (show_sample_notice)
                const TerminalLine(
                  'Sampled inspection locations',
                  role: TerminalRole.muted,
                ),
            ]
          : const [],

      // A permanent analytical report must not include arbitrary unranked
      // candidate paths merely because they were observed last.
      latest_path: active ? snapshot.latest_path?.value : null,
    );
  }

  /// Returns diagnostic lines, distinguishing unavailable state from zero issues.
  List<TerminalLine> _present_diagnostics(
    InspectionDiagnosticsSnapshot? diagnostics, {
    required int row_budget,
  }) {
    if (diagnostics == null) {
      return const [
        TerminalLine('INSPECTION ISSUE BREAKDOWN', role: TerminalRole.heading),
        TerminalLine(
          'Inspection diagnostics unavailable.',
          role: TerminalRole.muted,
        ),
      ];
    }

    final semantics = diagnostic_path_semantics;
    if (semantics == null) {
      throw StateError(
        'Diagnostic presentation requires target path semantics.',
      );
    }

    return const InspectionDiagnosticsPresenter().present(
      diagnostics,
      path_semantics: semantics,
      row_budget: row_budget,
    );
  }
}
