import 'package:rudra_diagnostics/rudra_diagnostics.dart';
import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';

import '../../filesystem/filesystem_telemetry.dart';
import '../../prune/prune_telemetry.dart';
import '../../scan/scan_telemetry.dart';
import '../../workflow/observation/workflow_telemetry.dart';
import '../execution_sample_record.dart';

/// Owns the typed channels and optional observation capabilities of one SDK
/// or trusted host. Construction installs no telemetry demand.
///
/// ```dart
/// final instrumentation = RudraInstrumentation();
/// final reporter = instrumentation.telemetry.reporter();
/// final report = await reporter.report();
/// await instrumentation.dispose();
/// ```
final class RudraInstrumentation {
  /// [configure] adds projections before freezing. [debug] optionally attaches
  /// debug sinks. [remote_types] includes wire outputs without local mappers.
  RudraInstrumentation({
    void Function(TelemetryRegistration)? configure,
    void Function(DebugObservation)? debug,
    Iterable<TelemetryRecordType> remote_types = const [],
  }) {
    final registration = TelemetryRegistration();
    register_filesystem_telemetry(registration);
    register_execution_telemetry(registration);
    register_scan_telemetry(registration);
    register_workflow_telemetry(registration);
    register_prune_telemetry(registration);
    configure?.call(registration);
    _registration = registration.snapshot();
    telemetry = Telemetry(
      events: events,
      registration: _registration,
      remote_types: remote_types,
    );
    debug?.call(_debug);
  }

  /// Shared record collection and local passive windows.
  late final Telemetry telemetry;
  late final TelemetryRegistration _registration;

  /// Original domain facts. Producers borrow only pre-resolved publishers.
  final events = EventRegistry();
  late final _debug = DebugObservation(events);

  /// Creates an isolated collector on [source] for a single authorized scan.
  /// Its owner disposes it at terminal publication or session release.
  Telemetry scan_collector(EventRegistry source) =>
      Telemetry(events: source, registration: _registration);

  /// Gracefully stops event admission and closes telemetry windows.
  /// Independent debug and event consumers can outlive application shutdown.
  /// Their owners may await individual handles or events.done separately.
  Future<void> dispose() async {
    events.retire();
    _debug.dispose();
    await telemetry.dispose();
  }
}
