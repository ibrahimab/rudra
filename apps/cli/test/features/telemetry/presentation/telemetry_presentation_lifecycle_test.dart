import 'dart:async';

import 'package:rudra_cli/src/core/rendering/renderer.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_presentation.dart';
import 'package:rudra_cli/src/features/telemetry/presentation/telemetry_view_model.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises presentation startup, terminal acknowledgement, failure and
/// resource release.
void main() {
  group('TelemetryPresentation resource lifecycle', () {
    test(
      'closure drains admitted rendering before releasing its renderer',
      () async {
        final source = TelemetrySource();

        final states = StreamController<RudraState>();

        final frame_started = Completer<void>();
        final acknowledgment = Completer<void>();

        var released = false;
        var closed = false;

        final presentation = TelemetryPresentation(
          renderer: _CallbackRenderer((_) {
            if (!frame_started.isCompleted) {
              frame_started.complete();
            }
          }),
          flush: () => acknowledgment.future,
          release: () {
            released = true;
          },
        );

        addTearDown(() async {
          if (!acknowledgment.isCompleted) {
            acknowledgment.complete();
          }

          await presentation.close();
          await states.close();
          await source.close();
        });

        final ready = presentation.start(states.stream);

        states.add(_state(source.current));

        await ready;

        final execution = source.begin();

        states.add(_state(source.current));

        await frame_started.future;

        final closing = presentation.close().then((_) {
          closed = true;
        });

        await Future<void>.delayed(Duration.zero);

        expect(closed, isFalse);
        expect(released, isFalse);

        // Presentation closure must not establish an execution outcome.
        expect(execution.is_active, isTrue);

        acknowledgment.complete();

        await closing;

        expect(closed, isTrue);
        expect(released, isTrue);

        await expectLater(presentation.wait_for_terminal(), throwsStateError);

        execution.finish(ExecutionTelemetryStatus.completed);

        expect(
          source.current.execution!.status,
          ExecutionTelemetryStatus.completed,
        );
      },
    );

    test('failure before readiness settles both lifecycle futures', () async {
      final states = StreamController<RudraState>();

      final failure = StateError('Initial observation failed.');

      final presentation = TelemetryPresentation(
        renderer: _CallbackRenderer(
          (_) => fail('Unavailable observation cannot be rendered.'),
        ),
      );

      addTearDown(() async {
        await presentation.close();
        await states.close();
      });

      final readiness = presentation.start(states.stream);

      final expected_readiness = expectLater(readiness, throwsA(same(failure)));

      final expected_terminal = expectLater(
        presentation.wait_for_terminal(),
        throwsA(same(failure)),
      );

      states.addError(failure);

      await expected_readiness;
      await expected_terminal;
    });

    test(
      'unexpected observation completion settles terminal waiters',
      () async {
        final states = StreamController<RudraState>();

        final presentation = TelemetryPresentation(
          renderer: _CallbackRenderer(
            (_) => fail('Empty telemetry has no frame to render.'),
          ),
        );

        addTearDown(() async {
          await presentation.close();
          await states.close();
        });

        final ready = presentation.start(states.stream);

        states.add(_state(const TelemetryState(execution: null)));

        await ready;

        final expected_terminal = expectLater(
          presentation.wait_for_terminal(),
          throwsStateError,
        );

        await states.close();

        await expected_terminal;
      },
    );
  });
}

/// Composes authoritative telemetry-only application state.
///
/// [telemetry] is an independently established immutable domain value.
RudraState _state(TelemetryState telemetry) {
  return RudraState(
    required_slices: [TelemetryState.key],
    slices: [StateSliceBinding(key: TelemetryState.key, value: telemetry)],
  );
}

/// Instrumented presentation renderer delegating to a fixture callback.
final class _CallbackRenderer implements Renderer<TelemetryViewModel> {
  /// Creates a renderer invoking [callback] for every admitted frame.
  const _CallbackRenderer(this.callback);

  /// Borrowed frame rendering callback.
  final void Function(TelemetryViewModel) callback;

  /// Delivers the supplied [view_model] to the fixture callback.
  @override
  void render(TelemetryViewModel view_model) {
    callback(view_model);
  }
}
