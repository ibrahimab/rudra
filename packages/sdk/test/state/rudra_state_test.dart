import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import 'fixtures/synthetic_state_slices.dart';
import 'fixtures/workflow_state_fixture.dart';

/// Verifies rudra state behavior through this file's focused tests.
void main() {
  group('typed application state', () {
    const count = SampleCount(7);
    const selection = SampleSelection(null);
    final count_binding = StateSliceBinding(key: SampleCount.key, value: count);
    final selection_binding = StateSliceBinding(
      key: SampleSelection.key,
      value: selection,
    );

    test('retains immutable, typed slices in stable order', () {
      final keys = <StateSliceKey<StateSlice>>[
        SampleSelection.key,
        SampleCount.key,
      ];
      final bindings = <StateSliceBinding<StateSlice>>[
        selection_binding,
        count_binding,
      ];
      final state = RudraState(required_slices: keys, slices: bindings);

      keys.clear();
      bindings.clear();

      final SampleCount? resolved_count = state.slice(SampleCount.key);
      final SampleSelection resolved_selection = state.require_slice(
        SampleSelection.key,
      );
      expect(resolved_count, same(count));
      expect(resolved_selection, same(selection));
      expect(resolved_selection.value, isNull);
      expect(state.slice(WorkflowsState.key), isNull);
      expect(() => state.workflows, throwsStateError);
      expect(state.slice_bindings, [count_binding, selection_binding]);
    });

    test(
      'rejects invalid keys and incompatible values at the binding boundary',
      () {
        expect(
          () => StateSliceKey<SampleCount>('unnamespaced'),
          throwsArgumentError,
        );
        expect(
          () => StateSliceKey<StateSlice>('test.application.generic'),
          throwsArgumentError,
        );
        expect(
          () => StateSliceBinding<StateSlice>(
            key: SampleCount.key,
            value: selection,
          ),
          throwsStateError,
        );
        expect(
          () => StateSliceBinding(
            key: SampleCount.key,
            value: const DerivedCount(7),
          ),
          throwsStateError,
        );
      },
    );

    test('rejects duplicate requirements and contributions', () {
      final conflicting_key = StateSliceKey<SampleSelection>(
        SampleCount.key.id,
      );
      final same_type = StateSliceKey<SampleCount>(
        'test.application.other_count',
      );

      for (final keys in [
        [SampleCount.key, SampleCount.key],
        [SampleCount.key, conflicting_key],
        [SampleCount.key, same_type],
      ]) {
        expect(
          () => RudraState(required_slices: keys, slices: [count_binding]),
          throwsStateError,
        );
      }

      expect(
        () => RudraState(
          required_slices: [SampleCount.key],
          slices: [count_binding, count_binding],
        ),
        throwsStateError,
      );
    });

    test('rejects missing, unknown or conflicting slice identities', () {
      final conflicting_key = StateSliceKey<SampleSelection>(
        SampleCount.key.id,
      );
      expect(
        () => RudraState(
          required_slices: [SampleCount.key, SampleSelection.key],
          slices: [count_binding],
        ),
        throwsStateError,
      );
      expect(
        () => RudraState(
          required_slices: [SampleCount.key],
          slices: [count_binding, selection_binding],
        ),
        throwsStateError,
      );
      expect(
        () => RudraState(
          required_slices: [conflicting_key],
          slices: [count_binding],
        ),
        throwsStateError,
      );
      expect(
        () => RudraState(required_slices: [], slices: []),
        throwsStateError,
      );

      final state = RudraState(
        required_slices: [SampleCount.key],
        slices: [count_binding],
      );
      expect(
        state.require_slice(StateSliceKey<SampleCount>(SampleCount.key.id)),
        same(count),
      );
      expect(() => state.slice(conflicting_key), throwsStateError);
    });
  });

  group('RudraState', () {
    test('always exposes a non-null workflow collection', () {
      final workflows = WorkflowsState(current_workflow: null);

      final state = workflow_state(workflows);

      expect(state.workflows, same(workflows));
      expect(state.workflows.current_workflow, isNull);
    });

    test('retains the supplied composite domain state', () {
      final snapshot = WorkflowSnapshot(
        identity: WorkflowIdentity(
          workflow_id: 'workflow-1',
          os_user_id: 'user-1',
          target_id: 'local-macos',
          root: TargetPath('/tmp'),
        ),
        version: 1,
        lifecycle: WorkflowLifecycle(id: 'test.active', is_terminal: false),
      );

      final workflows = WorkflowsState(current_workflow: snapshot);

      final state = workflow_state(workflows);

      expect(state.workflows.current_workflow, same(snapshot));
      expect(
        state.workflows.current_workflow!.identity.workflow_id,
        'workflow-1',
      );
    });

    test('separate application states retain their own snapshots', () {
      final first = workflow_state(WorkflowsState(current_workflow: null));

      final second_workflows = WorkflowsState(
        current_workflow: WorkflowSnapshot(
          identity: WorkflowIdentity(
            workflow_id: 'workflow-2',
            os_user_id: 'user-1',
            target_id: 'local-macos',
            root: TargetPath('/other'),
          ),
          version: 1,
          lifecycle: WorkflowLifecycle(id: 'test.active', is_terminal: false),
        ),
      );

      final second = workflow_state(second_workflows);

      expect(first.workflows.current_workflow, isNull);
      expect(
        second.workflows.current_workflow!.identity.workflow_id,
        'workflow-2',
      );
    });
  });
}
