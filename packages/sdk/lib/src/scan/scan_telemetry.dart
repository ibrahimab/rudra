import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_traversal/rudra_traversal.dart';

import 'scan_models.dart';

/// One admission or terminal scan transition.
final class TelemetryScanLifecycle implements TelemetryRecord {
  /// Preserves the host [scan_id] and domain [status].
  const TelemetryScanLifecycle(this.scan_id, this.status);

  /// Session-owned identity, absent for rejected admissions.
  final String? scan_id;

  /// Domain outcome at the publication boundary.
  final ScanStatus status;
}

/// Immutable traversal completion evidence.
final class TelemetryTraversalResult implements TelemetryRecord {
  /// Snapshots the resolved [base], terminal [status] and coverage [complete].
  const TelemetryTraversalResult(this.base, this.status, this.complete);

  /// Requested target-native path.
  final TargetPath base;

  /// Cooperative traversal outcome.
  final TraversalStatus status;

  /// Whether traversal covered its requested scope.
  final bool complete;
}

/// Registers scan and traversal projections in [registration].
void register_scan_telemetry(TelemetryRegistration registration) {
  registration
    ..add(
      TelemetryMapper<ScanSnapshot, TelemetryScanLifecycle>(
        'rudra.scan.lifecycle',
        (model) => [TelemetryScanLifecycle(model.id, model.status)],
        exact_output: true,
      ),
    )
    ..add(
      TelemetryMapper<TraversalResult, TelemetryTraversalResult>(
        'rudra.traversal.result',
        (model) => [
          TelemetryTraversalResult(
            model.scope.base,
            model.status,
            model.coverage.is_complete,
          ),
        ],
        exact_output: true,
      ),
    );
}
