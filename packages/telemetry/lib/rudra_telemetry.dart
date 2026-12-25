/// In-process typed telemetry. Composition owns each [Telemetry] and lends
/// producers its [TelemetryRecorder]. Captures and subscriptions have
/// independent lifetimes.
library;

export 'src/capture_storage.dart';
export 'src/event_hooks.dart';
export 'src/registration.dart';
export 'src/report.dart';
export 'src/telemetry.dart';
