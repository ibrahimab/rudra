import 'dart:async';
import 'dart:convert';

import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../state/fixtures/synthetic_state_slices.dart';
import 'support/telemetry_fixture.dart';

/// Exercises the typed telemetry slice, codec payload validation and
/// independent composite delivery.
void main() {
  group('Telemetry state contribution', () {
    test('distinguishes an absent slice from established empty telemetry', () {
      final empty = const TelemetryState(execution: null);

      final state = RudraState(
        required_slices: [TelemetryState.key],
        slices: [StateSliceBinding(key: TelemetryState.key, value: empty)],
      );

      expect(state.telemetry, same(empty));
      expect(state.telemetry.execution, isNull);

      final unrelated = RudraState(
        required_slices: [SampleCount.key],
        slices: [
          StateSliceBinding(key: SampleCount.key, value: const SampleCount(0)),
        ],
      );

      expect(unrelated.slice(TelemetryState.key), isNull);

      expect(() => unrelated.telemetry, throwsStateError);
    });

    test('round trips established empty state through the composite codec', () {
      final codec = RudraStateCodec(
        codecs: [const TelemetryStateCodec().slice_codec],
      );

      final state = RudraState(
        required_slices: [TelemetryState.key],
        slices: [
          StateSliceBinding(
            key: TelemetryState.key,
            value: const TelemetryState(execution: null),
          ),
        ],
      );

      final restored = codec.decode(
        jsonDecode(jsonEncode(codec.encode(state))),
      );

      expect(restored.telemetry.execution, isNull);
    });

    test(
      'round trips real terminal telemetry through composite serialization',
      () {
        final fixture = TelemetryFixture();

        addTearDown(fixture.close);

        final execution = fixture.source.begin();

        execution.consume(observed('/workspace/file', size: 4096));
        execution.consume(inspection_failure('/workspace/private'));

        fixture.advance(const Duration(seconds: 2), publish: false);

        execution.finish(ExecutionTelemetryStatus.completed);

        final state = RudraState(
          required_slices: [TelemetryState.key],
          slices: [
            StateSliceBinding(
              key: TelemetryState.key,
              value: fixture.source.current,
            ),
          ],
        );

        final codec = RudraStateCodec(
          codecs: [const TelemetryStateCodec().slice_codec],
        );

        final encoded = codec.encode(state);

        final restored = codec.decode(jsonDecode(jsonEncode(encoded)));

        expect(codec.encode(restored), encoded);

        final snapshot = restored.telemetry.execution!;

        expect(snapshot.logical_bytes, 4096);
        expect(snapshot.inspection_issues, 1);
        expect(snapshot.total_observations, 2);
        expect(snapshot.average_observations_per_second, 1);
        expect(snapshot.latest_path!.value, '/workspace/private');
        expect(snapshot.status, ExecutionTelemetryStatus.completed);
      },
    );

    test('rejects malformed or inconsistent telemetry representations', () {
      final fixture = TelemetryFixture();

      addTearDown(fixture.close);

      final execution = fixture.source.begin();

      execution.consume(observed('/file', size: 10));

      execution.finish(ExecutionTelemetryStatus.completed);

      const codec = TelemetryStateCodec();

      final encoded = codec.encode(fixture.source.current);

      final payload = Map<String, Object?>.of(
        encoded['execution']! as Map<String, Object?>,
      );

      final invalid_payloads = [
        <String, Object?>{},
        {'execution': null, 'unexpected': true},
        {
          'execution': {...payload, 'status': 'unknown'},
        },
        {
          'execution': {...payload, 'logical_bytes': -1},
        },
        {
          'execution': {...payload, 'regular_files': '1'},
        },
        {
          'execution': {...payload, 'missing_logical_sizes': 2},
        },
        {
          'execution': {...payload, 'latest_path': null},
        },
        {
          'execution': {...payload, 'sample_observations': 100},
        },
        {
          'execution': {...payload, 'sample_microseconds': -1},
        },
        {
          'execution': {...payload, 'unexpected': true},
        },
        {
          'execution': {...payload}..remove('elapsed_microseconds'),
        },
      ];

      for (final invalid in invalid_payloads) {
        expect(
          () => codec.decode(invalid),
          throwsFormatException,
          reason: invalid.toString(),
        );
      }
    });
  });

  group('Composite telemetry publication', () {
    test('independent domains update without rebuilding each other', () async {
      final fixture = TelemetryFixture();

      const initial_count = SampleCount(0);

      final counts = StreamController<SampleCount>()..add(initial_count);

      final telemetry_source = StateSliceSource(
        codec: const TelemetryStateCodec().slice_codec,
        observe: fixture.source.observe,
      );

      final count_source = StateSliceSource(
        codec: SampleCount.codec,
        observe: () => counts.stream,
      );

      final publication = StatePublication(
        generation: 'telemetry-test',
        observe_state: () => coordinate_state<RudraState>((inputs) {
          final telemetry = telemetry_source.retain(inputs);
          final count = count_source.retain(inputs);

          return () => RudraState(
            required_slices: [TelemetryState.key, SampleCount.key],
            slices: [telemetry(), count()],
          );
        }),
      );

      addTearDown(() async {
        await publication.close();
        await counts.close();
        await fixture.close();
      });

      await publication.start();

      final initial = publication.latest!.state;

      expect(initial.telemetry.execution, isNull);
      expect(initial.require_slice(SampleCount.key), same(initial_count));

      final execution = fixture.source.begin();

      execution.consume(observed('/file', size: 10));

      fixture.advance(const Duration(seconds: 1));

      await settle_observation();

      final updated = publication.latest!.state;

      expect(updated.telemetry.execution!.logical_bytes, 10);
      expect(updated.require_slice(SampleCount.key), same(initial_count));

      const next_count = SampleCount(1);

      counts.add(next_count);

      await settle_observation();

      final changed = publication.latest!.state;

      expect(changed.telemetry, same(updated.telemetry));
      expect(changed.require_slice(SampleCount.key), same(next_count));

      execution.finish(ExecutionTelemetryStatus.completed);

      await settle_observation();

      final terminal = publication.latest!.state;

      expect(
        terminal.telemetry.execution!.status,
        ExecutionTelemetryStatus.completed,
      );

      expect(terminal.require_slice(SampleCount.key), same(next_count));
    });

    test(
      'slow publication consumers still receive retained terminal state',
      () async {
        final fixture = TelemetryFixture();

        final contribution = StateSliceSource(
          codec: const TelemetryStateCodec().slice_codec,
          observe: fixture.source.observe,
        );

        final publication = StatePublication(
          generation: 'bounded-telemetry-test',
          observe_state: () => coordinate_state<RudraState>((inputs) {
            final retain = contribution.retain(inputs);

            return () => RudraState(
              required_slices: [TelemetryState.key],
              slices: [retain()],
            );
          }),
        );

        final gate = Completer<void>();
        final terminal_seen = Completer<void>();

        final deliveries = <RudraState>[];

        await publication.start();

        final subscription = publication.subscribe(
          deliver: (snapshot) async {
            deliveries.add(snapshot.state);

            if (deliveries.length == 1) {
              await gate.future;
            }

            if (snapshot.state.telemetry.execution?.status.is_terminal ==
                true) {
              terminal_seen.complete();
            }
          },
        );

        addTearDown(() async {
          if (!gate.isCompleted) {
            gate.complete();
          }

          await subscription.cancel();
          await publication.close();
          await fixture.close();
        });

        await settle_observation();

        final execution = fixture.source.begin();

        for (var index = 0; index < 20; index++) {
          execution.consume(observed('/file', size: 1));

          fixture.advance(const Duration(milliseconds: 250));

          await settle_observation();
        }

        execution.finish(ExecutionTelemetryStatus.completed);

        await settle_observation();

        expect(deliveries.length, 1);

        expect(
          publication.latest!.state.telemetry.execution!.status,
          ExecutionTelemetryStatus.completed,
        );

        gate.complete();

        await terminal_seen.future;

        expect(deliveries.length, 2);

        expect(deliveries.last.telemetry.execution!.total_observations, 20);
      },
    );
  });
}
