import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presenter.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_view_model.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Covers product scan telemetry when diagnostics hit their retention bound.
void main() {
  test('sample notice fits the diagnostic viewport and telemetry preserves full totals', () async {
    final telemetry = TelemetrySource();
    final diagnostics = InspectionDiagnosticsSource(
      base: TargetPath('/scan'),
      maximum_locations: 10,
    );
    try {
      final execution = telemetry.begin();
      diagnostics.begin(execution_id: execution.execution_id);
      for (var index = 0; index < 40; index++) {
        final observation = FilesystemObservation.failure(
          InspectionIssue(
            code: TargetInspectionErrorCode.permissionDenied,
            operation: TargetInspectionOperation.inspect,
            path: TargetPath('/scan/failure-$index'),
            message: 'Fixture inspection denied.',
          ),
        );
        execution.consume(observation);
        diagnostics.consume(observation);
      }
      diagnostics.finish();
      execution.finish(ExecutionTelemetryStatus.completed);

      final terminal = telemetry.current.execution!;
      // Use an active frame with the same measurements to exercise the
      // optional sample notice, which is hidden in the terminal summary.
      final active = ExecutionTelemetrySnapshot(
        execution_id: terminal.execution_id,
        status: ExecutionTelemetryStatus.active,
        regular_files: terminal.regular_files,
        directories: terminal.directories,
        other_entries: terminal.other_entries,
        inspection_issues: terminal.inspection_issues,
        logical_bytes: terminal.logical_bytes,
        missing_logical_sizes: terminal.missing_logical_sizes,
        elapsed: terminal.elapsed,
        sample_elapsed: terminal.sample_elapsed,
        sample_observations: terminal.sample_observations,
        latest_path: terminal.latest_path,
      );
      final view =
          const TelemetryPresenter(
            diagnostic_path_semantics: PosixTargetPathSemantics(),
          ).present(
            active,
            animation_phase: 0,
            diagnostics: diagnostics.current.execution,
            diagnostics_are_sampled: true,
          );
      expect(
        view.measurements.map((line) => line.text),
        contains('Inspection issues: 40'),
      );
      expect(
        view.inspection_diagnostics.last.text,
        'Sampled inspection locations',
      );
      expect(
        view.inspection_diagnostics.length,
        lessThanOrEqualTo(TelemetryViewModel.inspection_diagnostic_rows),
      );
    } finally {
      await telemetry.close();
      await diagnostics.close();
    }
  });
}
