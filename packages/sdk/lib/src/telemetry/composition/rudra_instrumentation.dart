import 'package:rudra_telemetry/rudra_telemetry.dart';

import '../../filesystem/filesystem_telemetry.dart';
import '../../prune/prune_telemetry.dart';
import '../../scan/scan_telemetry.dart';
import '../../workflow/observation/workflow_telemetry.dart';
import '../execution_sample_record.dart';

/// Composes feature-owned projections and observation taps for one owner.
///
/// Host composition may register additional synchronous hooks on [events] or
/// attach live observers to [telemetry] before admitting application work.
final class RudraInstrumentation {
  /// Extends the standard mappers with [configure] before freezing dispatch.
  RudraInstrumentation({void Function(TelemetryRegistration)? configure}) {
    telemetry = create_rudra_telemetry(configure: configure);
    events = EventHooks<Object>(on_failure: telemetry.diagnose_hook)
      ..on<Object>(telemetry.record);
  }

  /// Shared record dispatcher and capture owner.
  late final Telemetry telemetry;

  /// Hook registrations for the original domain values.
  late final EventHooks<Object> events;

  /// Releases hooks, listeners and open reports. Repeated disposal is safe.
  Future<void> dispose() {
    events.dispose();
    return telemetry.dispose();
  }
}

/// Returns an owned runtime with the standard feature mappings and the
/// optional contributions of [configure]. Construction acquires no I/O.
Telemetry create_rudra_telemetry({
  void Function(TelemetryRegistration)? configure,
}) {
  final registration = TelemetryRegistration();
  register_filesystem_telemetry(registration);
  register_execution_telemetry(registration);
  register_scan_telemetry(registration);
  register_workflow_telemetry(registration);
  register_prune_telemetry(registration);
  configure?.call(registration);
  return Telemetry(registration: registration);
}
