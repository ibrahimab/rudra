import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';

/// Deterministic execution telemetry timing fixture.
///
/// Advances time only when requested by the test. No wall-clock
/// timers or filesystem operations are required.
///
/// Advance the fake clock and deliver an active sample without a wall-clock
/// timer.
///
/// Example:
/// ```dart
/// final fixture = TelemetryFixture();
/// try {
///   fixture.source.begin();
///   fixture.advance(const Duration(seconds: 1));
///   assert(fixture.source.current.execution!.elapsed == const Duration(seconds: 1));
/// } finally {
///   await fixture.close();
/// }
/// ```
final class TelemetryFixture {
  /// Creates an initially empty telemetry fixture.
  TelemetryFixture() {
    source = TelemetrySource(
      monotonic_now: () => now,
      periodic_timer: (interval, callback) {
        timer = ManualTimer(callback);

        return timer!;
      },
    );
  }

  /// Owned authoritative telemetry source.
  late final TelemetrySource source;

  /// Manually controlled monotonic clock reading.
  Duration now = Duration.zero;

  /// Latest execution publication timer.
  ManualTimer? timer;

  /// Advances the clock by [duration].
  ///
  /// When [publish] is true, invokes one scheduled publication tick.
  void advance(Duration duration, {bool publish = true}) {
    now += duration;

    if (publish) {
      timer?.fire();
    }
  }

  /// Releases the owned telemetry source.
  Future<void> close() => source.close();
}

/// Implements a deterministic manually triggered periodic timer.
///
/// Manually deliver one tick, then confirm that cancellation prevents later
/// ticks.
///
/// Example:
/// ```dart
/// var deliveries = 0;
/// final timer = ManualTimer((_) => deliveries++);
/// timer.fire();
/// timer.cancel();
/// timer.fire();
/// assert(deliveries == 1);
/// ```
final class ManualTimer implements Timer {
  /// Creates a timer invoking [callback] on each manual tick.
  ManualTimer(this.callback);

  /// Borrowed timer callback.
  final void Function(Timer) callback;

  /// Whether this timer remains active.
  bool _active = true;

  /// Number of manually delivered timer ticks.
  int _tick = 0;

  /// Whether the fake timer still accepts manual callback ticks.
  @override
  bool get isActive => _active;

  /// Number of elapsed ticks advanced by the fixture.
  @override
  int get tick => _tick;

  /// Delivers one tick while the timer remains active.
  void fire() {
    if (!_active) {
      return;
    }

    _tick++;

    callback(this);
  }

  /// Prevents further callback delivery.
  @override
  void cancel() {
    _active = false;
  }
}

/// Creates a synthetic successful filesystem observation.
///
/// [path] identifies the observed entry.
/// [kind] defaults to a regular file.
/// [size] optionally supplies logical size metadata.
FilesystemObservation observed(
  String path, {
  FilesystemEntryKind kind = FilesystemEntryKind.regularFile,
  int? size,
}) {
  return FilesystemObservation.success(
    FilesystemEntry(
      path: TargetPath(path),
      kind: kind,
      metadata: FilesystemMetadata(logical_size_bytes: size),
    ),
  );
}

/// Returns an unsuccessful permission-denied inspection observation.
FilesystemObservation inspection_failure(String path) {
  return FilesystemObservation.failure(
    InspectionIssue(
      path: TargetPath(path),
      operation: TargetInspectionOperation.inspect,
      code: TargetInspectionErrorCode.permissionDenied,
      message: 'Injected inspection failure.',
    ),
  );
}

/// Allows scheduled stream delivery and microtasks to settle.
///
/// Does not depend on a measured wall-clock interval.
Future<void> settle_observation() => Future<void>.delayed(Duration.zero);
