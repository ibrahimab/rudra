import 'package:rudra_telemetry/rudra_telemetry.dart';

import '../processing/workflow_processing_result.dart';
import '../processing/workflow_submission_resolution.dart';

/// One newly appended outcome at a workflow-local journal version.
final class TelemetryWorkflowOutcome implements TelemetryRecord {
  /// Snapshots the [workflow_id], [version], [event_type] and command [correlation_id].
  const TelemetryWorkflowOutcome(
    this.workflow_id,
    this.version,
    this.event_type,
    this.correlation_id,
  );

  /// Durable workflow identity.
  final String workflow_id;

  /// Committed workflow-local version.
  final int version;

  /// Feature-owned semantic name of the outcome.
  final String event_type;

  /// Correlation of the accepted command responsible for this append.
  final String correlation_id;
}

/// Resolution received by a frontend, including on an idempotent retry.
final class TelemetryWorkflowResolution implements TelemetryRecord {
  /// Retains the immutable [resolution] from the authoritative response.
  const TelemetryWorkflowResolution(this.resolution);

  /// Submission receipt, status and optional durable journal reference.
  final WorkflowSubmissionResolution resolution;
}

/// Projects each newly committed event and independently maps SDK responses.
void register_workflow_telemetry(TelemetryRegistration registration) {
  registration
    ..add(
      TelemetryMapper<WorkflowProcessingCommitted, TelemetryWorkflowOutcome>(
        'rudra.workflow.outcome',
        (committed) sync* {
          final plan = committed.plan;
          var version = plan.previous_state?.version ?? 0;
          for (final event in plan.events_to_append) {
            yield TelemetryWorkflowOutcome(
              plan.resulting_state.identity.workflow_id,
              ++version,
              event.event_type,
              plan.submission.receipt.correlation_id,
            );
          }
        },
        exact_output: true,
      ),
    )
    ..add(
      TelemetryMapper<
        WorkflowSubmissionResolution,
        TelemetryWorkflowResolution
      >(
        'rudra.workflow.resolution',
        (resolution) => [TelemetryWorkflowResolution(resolution)],
        exact_output: true,
      ),
    );
}
