import 'dart:convert';

import 'package:rudra_sdk/rudra_sdk.dart';

import 'package:test/test.dart';

import '../../../workflow/messaging/fixtures/serialization_features.dart';

import '../../fixtures/synthetic_state_slices.dart';
import '../../fixtures/workflow_state_fixture.dart';

/// Verifies serialization of owner-scoped workflow collections
/// and complete composite Rudra application state.
void main() {
  final host_runtime = create_serialization_runtime(
    features: [const CounterFeatureModule(), const FindingsFeatureModule()],
  );

  final client_runtime = create_serialization_runtime(
    features: [const FindingsFeatureModule(), const CounterFeatureModule()],
  );

  final workflows_codec = WorkflowsStateCodec(runtime: host_runtime);

  final host_codec = standard_state_codec(workflow_runtime: host_runtime);

  final client_codec = standard_state_codec(workflow_runtime: client_runtime);

  final identity = WorkflowIdentity(
    workflow_id: 'workflow-001',
    os_user_id: 'user-001',
    target_id: 'local-macos',
    root: TargetPath('/workspace'),
  );

  final snapshot = WorkflowSnapshot(
    identity: identity,
    lifecycle: host_runtime.lifecycles[CounterFeatureModule.lifecycle_id]!,
    version: 12,
    slices: [
      WorkflowSliceBinding<CounterSlice>(
        key: CounterSlice.key,
        value: const CounterSlice(42),
      ),
      WorkflowSliceBinding<FindingsSlice>(
        key: FindingsSlice.key,
        value: const FindingsSlice('Obsolete SDK'),
      ),
    ],
  );

  final state = workflow_state(WorkflowsState(current_workflow: snapshot));

  final absent_state = workflow_state(WorkflowsState(current_workflow: null));

  const absent_payload = <String, Object?>{
    'workflows': {'current_workflow': null},
  };

  group('independent application slice codecs', () {
    final count = SampleCount.codec;
    final selection = SampleSelection.codec;
    final registrations = <StateSliceCodec<StateSlice>>[
      selection,
      workflows_codec.slice_codec,
      count,
    ];
    final sender = RudraStateCodec(codecs: registrations);
    final receiver = RudraStateCodec(codecs: registrations.reversed);

    final composite = RudraState(
      required_slices: sender.required_slices,
      slices: [
        StateSliceBinding(
          key: SampleSelection.key,
          value: const SampleSelection(null),
        ),
        StateSliceBinding(key: WorkflowsState.key, value: state.workflows),
        StateSliceBinding(key: SampleCount.key, value: const SampleCount(7)),
      ],
    );

    test('round-trips three concrete domains in deterministic wire order', () {
      final payload = sender.encode(composite);
      final restored = receiver.decode(jsonDecode(jsonEncode(payload)));
      final SampleCount count_state = restored.require_slice(SampleCount.key);
      final SampleSelection selection_state = restored.require_slice(
        SampleSelection.key,
      );

      expect(payload.keys, [count.wire_id, selection.wire_id, 'workflows']);
      expect(count_state.value, 7);
      expect(selection_state.value, isNull);
      expect(restored.workflows.current_workflow?.version, 12);
      expect(jsonEncode(receiver.encode(restored)), jsonEncode(payload));

      final mutable = [...registrations];
      final frozen_codec = RudraStateCodec(codecs: mutable);
      mutable.clear();
      expect(frozen_codec.encode(composite), payload);
    });

    test('rejects duplicate identities, types and wire registrations', () {
      final conflicting_id = StateSliceCodec(
        key: StateSliceKey<SampleSelection>(SampleCount.key.id),
        encode: (value) => value.value,
        decode: (payload) => selection.decode_binding(payload).value,
      );
      final duplicate_wire = StateSliceCodec(
        key: SampleSelection.key,
        wire_id: count.wire_id,
        encode: (value) => value.value,
        decode: (payload) => selection.decode_binding(payload).value,
      );
      final duplicate_type = StateSliceCodec(
        key: StateSliceKey<SampleCount>('test.application.other'),
        encode: (value) => value.value,
        decode: (payload) => count.decode_binding(payload).value,
      );

      for (final codecs in [
        [count, count],
        [count, conflicting_id],
        [count, duplicate_wire],
        [count, duplicate_type],
        <StateSliceCodec<StateSlice>>[],
      ]) {
        expect(() => RudraStateCodec(codecs: codecs), throwsStateError);
      }
    });

    test(
      'rejects invalid registration and incompatible reconstructed types',
      () {
        expect(
          () => StateSliceCodec<StateSlice>(
            key: SampleCount.key,
            encode: (_) => 0,
            decode: (_) => const SampleSelection(null),
          ),
          throwsStateError,
        );
        final invalid_decoder = StateSliceCodec(
          key: SampleCount.key,
          encode: (value) => value.value,
          decode: (_) => const DerivedCount(7),
        );
        expect(
          () =>
              RudraStateCodec(codecs: [invalid_decoder])
                  .decode({count.wire_id: 7}),
          throwsStateError,
        );
      },
    );

    test(
      'rejects missing, unknown and invalid fields before exposing state',
      () {
        final valid = sender.encode(composite);
        for (final payload in [
          {...valid}..remove(selection.wire_id),
          {...valid, 'test.application.unknown': true},
          {...valid, count.wire_id: -1},
          {...valid, selection.wire_id: 42},
          {...valid, 'workflows': null},
        ]) {
          expect(() => receiver.decode(payload), throwsFormatException);
        }

        expect(() => receiver.encode(absent_state), throwsStateError);
        expect(() => client_codec.encode(composite), throwsStateError);

        // Each side can form a valid snapshot for its own composition. The
        // codec still rejects a colliding key with a different concrete type.
        final conflict = StateSliceKey<SampleSelection>(SampleCount.key.id);
        final incompatible = RudraState(
          required_slices: [conflict],
          slices: [
            StateSliceBinding(
              key: conflict,
              value: const SampleSelection(null),
            ),
          ],
        );
        expect(
          () => RudraStateCodec(codecs: [count]).encode(incompatible),
          throwsStateError,
        );
      },
    );
  });

  group('workflow collection serialization', () {
    test('round-trips an explicitly absent current workflow', () {
      final workflows = WorkflowsState(current_workflow: null);

      final payload = workflows_codec.encode(workflows);

      expect(payload, {'current_workflow': null});

      final restored = workflows_codec.decode(payload);

      expect(restored.current_workflow, isNull);
    });

    test('round-trips an established nonterminal workflow', () {
      final payload = workflows_codec.encode(state.workflows);
      final restored = workflows_codec.decode(payload);

      expect(restored.current_workflow, isNotNull);

      expect(
        restored.current_workflow!.identity.workflow_id,
        identity.workflow_id,
      );

      expect(restored.current_workflow!.version, snapshot.version);

      expect(restored.current_workflow!.is_terminal, isFalse);
    });

    test('rejects missing or malformed current-workflow selectors', () {
      final invalid_payloads = <Object?>[
        null,
        [],
        <String, Object?>{},
        {'unexpected': null},
        {'current_workflow': true},
        {'current_workflow': <String, Object?>{}},
        {'current_workflow': null, 'unexpected': true},
      ];

      for (final payload in invalid_payloads) {
        expect(
          () => workflows_codec.decode(payload),
          throwsA(isA<FormatException>()),
        );
      }
    });

    test('rejects terminal snapshots as current unfinished workflows', () {
      final encoded = workflows_codec.encode(state.workflows);

      final current = encoded['current_workflow'] as Map<String, Object?>;

      expect(
        () => workflows_codec.decode({
          'current_workflow': {...current, 'lifecycle': 'rudra.workflow.ended'},
        }),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('composite application state serialization', () {
    test('round-trips verified absence through the complete hierarchy', () {
      final payload = host_codec.encode(absent_state);

      expect(payload, absent_payload);

      final restored = client_codec.decode(jsonDecode(jsonEncode(payload)));

      expect(restored.workflows, isA<WorkflowsState>());
      expect(restored.workflows.current_workflow, isNull);
    });

    test(
      'reconstructs concrete application state across independent runtimes',
      () {
        final payload = host_codec.encode(state);

        final restored = client_codec.decode(jsonDecode(jsonEncode(payload)));

        expect(restored, isA<RudraState>());
        expect(restored.workflows, isA<WorkflowsState>());

        final workflow = restored.workflows.current_workflow!;

        expect(workflow.identity.workflow_id, identity.workflow_id);
        expect(workflow.identity.os_user_id, identity.os_user_id);
        expect(workflow.identity.target_id, identity.target_id);
        expect(workflow.identity.root.value, identity.root.value);

        expect(workflow.version, snapshot.version);

        expect(
          workflow.lifecycle,
          same(client_runtime.lifecycles[CounterFeatureModule.lifecycle_id]),
        );

        final CounterSlice? counter = workflow.slice(CounterSlice.key);

        final FindingsSlice? findings = workflow.slice(FindingsSlice.key);

        expect(counter, isNotNull);
        expect(counter!.count, 42);

        expect(findings, isNotNull);
        expect(findings!.finding, 'Obsolete SDK');

        expect(client_codec.encode(restored), payload);
      },
    );

    test('rejects malformed application-state representations', () {
      final invalid_payloads = <Object?>[
        null,
        [],
        'state',
        <String, Object?>{},
        {'workflows': null},
        {'workflows': <String, Object?>{}},
        {
          'workflows': {'current_workflow': null},
          'unexpected': null,
        },
      ];

      for (final payload in invalid_payloads) {
        expect(
          () => client_codec.decode(payload),
          throwsA(isA<FormatException>()),
        );
      }
    });

    test('does not interpret an invalid snapshot as verified absence', () {
      final payload = <String, Object?>{
        'workflows': {
          'current_workflow': {'invalid': true},
        },
      };

      expect(
        () => client_codec.decode(payload),
        throwsA(isA<FormatException>()),
      );

      expect(
        client_codec.decode(absent_payload).workflows.current_workflow,
        isNull,
      );
    });

    test('rejects application state containing unsupported feature slices', () {
      final incomplete_runtime = create_serialization_runtime(
        features: [const CounterFeatureModule()],
      );

      final incomplete_codec = standard_state_codec(
        workflow_runtime: incomplete_runtime,
      );

      final payload = host_codec.encode(state);

      expect(
        () => incomplete_codec.decode(payload),
        throwsA(isA<FormatException>()),
      );
    });

    test('requires complete serialization configuration at construction', () {
      final runtime = create_serialization_runtime(
        features: [const DomainOnlyFeatureModule()],
      );

      expect(
        () => standard_state_codec(workflow_runtime: runtime),
        throwsStateError,
      );
    });
  });
}
