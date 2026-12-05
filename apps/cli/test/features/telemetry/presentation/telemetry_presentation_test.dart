import 'dart:async';

import 'package:rudra_cli/src/core/rendering/renderer.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presentation.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_view_model.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Checks paced frames, coalescing during slow output and terminal priority
/// with injected ticks.
void main() {
  group('Reactive telemetry presentation', () {
    test('animates independently of authoritative state updates', () async {
      final states = StreamController<RudraState>();

      final renderer = _RecordingRenderer();

      late _ManualTimer timer;

      final presentation = TelemetryPresentation(
        renderer: renderer,
        periodic_timer: (interval, callback) {
          expect(interval, TelemetryPresentation.default_frame_interval);

          timer = _ManualTimer(callback);

          return timer;
        },
      );

      addTearDown(() async {
        await presentation.close();
        await states.close();
      });

      final ready = presentation.start(states.stream);

      states.add(_state());

      await ready;

      expect(renderer.frames, isEmpty);

      states.add(_state(status: ExecutionTelemetryStatus.active));

      await _settle();

      expect(renderer.frames.length, 1);

      final first = renderer.frames.single;

      timer.fire();

      await _settle();

      expect(renderer.frames.length, 2);

      final second = renderer.frames.last;

      expect(second.animation_phase, greaterThan(first.animation_phase));

      // No authoritative state update has occurred between these frames.
      expect(
        second.measurements.map((line) => line.text),
        first.measurements.map((line) => line.text),
      );

      states.add(_state(status: ExecutionTelemetryStatus.completed));

      await presentation.wait_for_terminal();

      expect(timer.isActive, isFalse);
      expect(renderer.frames.last.status, 'COMPLETED');
      expect(renderer.frames.last.is_active, isFalse);

      final count = renderer.frames.length;

      timer.fire();

      await _settle();

      expect(renderer.frames.length, count);
    });

    test('coalesces slow rendering and prioritizes terminal output', () async {
      final states = StreamController<RudraState>();

      final renderer = _RecordingRenderer();

      final gate = Completer<void>();

      late _ManualTimer timer;

      final presentation = TelemetryPresentation(
        renderer: renderer,
        flush: () => gate.future,
        periodic_timer: (interval, callback) {
          timer = _ManualTimer(callback);

          return timer;
        },
      );

      addTearDown(() async {
        if (!gate.isCompleted) {
          gate.complete();
        }

        await presentation.close();
        await states.close();
      });

      final ready = presentation.start(states.stream);

      states.add(_state());

      await ready;

      states.add(_state(status: ExecutionTelemetryStatus.active));

      await _settle();

      expect(renderer.frames.length, 1);

      for (var index = 0; index < 100; index++) {
        timer.fire();
      }

      states.add(_state(status: ExecutionTelemetryStatus.completed));

      await _settle();

      expect(renderer.frames.length, 1);
      expect(timer.isActive, isFalse);

      gate.complete();

      await presentation.wait_for_terminal();

      expect(renderer.frames.length, 2);
      expect(renderer.frames.last.status, 'COMPLETED');
    });

    test(
      'rendering failure does not alter authoritative execution state',
      () async {
        final source = TelemetrySource();

        final failure = StateError('Injected rendering failure.');

        final renderer = _RecordingRenderer(failure: failure);

        final contribution = StateSliceSource(
          codec: const TelemetryStateCodec().slice_codec,
          observe: source.observe,
        );

        final presentation = TelemetryPresentation(renderer: renderer);

        addTearDown(() async {
          await presentation.close();
          await source.close();
        });

        await presentation.start(
          coordinate_state<RudraState>((inputs) {
            final retain = contribution.retain(inputs);

            return () => RudraState(
              required_slices: [TelemetryState.key],
              slices: [retain()],
            );
          }),
        );

        final execution = source.begin();

        await expectLater(
          presentation.wait_for_terminal(),
          throwsA(same(failure)),
        );

        expect(source.current.is_active, isTrue);

        execution.finish(ExecutionTelemetryStatus.completed);

        expect(
          source.current.execution!.status,
          ExecutionTelemetryStatus.completed,
        );
      },
    );

    test('authoritative observation failure terminates presentation', () async {
      final states = StreamController<RudraState>();

      final renderer = _RecordingRenderer();

      final presentation = TelemetryPresentation(renderer: renderer);

      addTearDown(() async {
        await presentation.close();
        await states.close();
      });

      final ready = presentation.start(states.stream);

      states.add(_state());

      await ready;

      final failure = StateError('Authoritative source unavailable.');

      states.addError(failure);

      await expectLater(
        presentation.wait_for_terminal(),
        throwsA(same(failure)),
      );
    });

    test('closure releases observation and renderer resources', () async {
      var cancelled = false;
      var released = false;

      final states = StreamController<RudraState>(
        onCancel: () {
          cancelled = true;
        },
      );

      final presentation = TelemetryPresentation(
        renderer: _RecordingRenderer(),
        release: () {
          released = true;
        },
      );

      final ready = presentation.start(states.stream);

      states.add(_state());

      await ready;

      await presentation.close();

      expect(cancelled, isTrue);
      expect(released, isTrue);

      await states.close();
    });
  });
}

/// Creates an immutable telemetry-only composite application state.
///
/// A null [status] represents an established empty domain.
RudraState _state({ExecutionTelemetryStatus? status}) {
  return RudraState(
    required_slices: [TelemetryState.key],
    slices: [
      StateSliceBinding(
        key: TelemetryState.key,
        value: TelemetryState(
          execution: status == null
              ? null
              : ExecutionTelemetrySnapshot(
                  execution_id: 1,
                  status: status,
                  regular_files: 1,
                  directories: 0,
                  other_entries: 0,
                  inspection_issues: 0,
                  logical_bytes: 10,
                  missing_logical_sizes: 0,
                  elapsed: const Duration(seconds: 1),
                  sample_elapsed: const Duration(seconds: 1),
                  sample_observations: 1,
                  latest_path: TargetPath('/file'),
                ),
        ),
      ),
    ],
  );
}

/// Records presentation frames without writing terminal output.
final class _RecordingRenderer implements Renderer<TelemetryViewModel> {
  /// Creates a renderer with an optional injected [failure].
  _RecordingRenderer({this.failure});

  /// Recorded immutable presentation frames.
  final List<TelemetryViewModel> frames = [];

  /// Optional injected rendering failure.
  final Object? failure;

  /// Records [view_model] or propagates the injected failure.
  @override
  void render(TelemetryViewModel view_model) {
    final failure = this.failure;

    if (failure != null) {
      throw failure;
    }

    frames.add(view_model);
  }
}

/// Manually controlled frontend animation timer.
final class _ManualTimer implements Timer {
  /// Creates a timer invoking [callback] on manual ticks.
  _ManualTimer(this.callback);

  /// Borrowed timer callback.
  final void Function(Timer) callback;

  bool _active = true;
  int _tick = 0;

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;

  /// Delivers one animation tick while active.
  void fire() {
    if (_active) {
      _tick++;

      callback(this);
    }
  }

  /// Prevents further animation callbacks.
  @override
  void cancel() {
    _active = false;
  }
}

/// Allows pending stream delivery and rendering microtasks to settle.
Future<void> _settle() => Future<void>.delayed(Duration.zero);
