import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

import '../fixtures/workflow_state_fixture.dart';

/// Checks generation and revision identity on validated publication snapshots.
void main() {
  final state = workflow_state(WorkflowsState(current_workflow: null));

  test('retains publication metadata and immutable application state', () {
    final snapshot = StatePublicationSnapshot(
      generation: 'generation-a',
      revision: 1,
      state: state,
    );

    expect(snapshot.generation, 'generation-a');
    expect(snapshot.revision, 1);
    expect(snapshot.state, same(state));
  });

  test('rejects blank publication generations', () {
    expect(
      () =>
          StatePublicationSnapshot(generation: ' ', revision: 1, state: state),
      throwsArgumentError,
    );
  });

  test('rejects non-positive publication revisions', () {
    for (final revision in [0, -1]) {
      expect(
        () => StatePublicationSnapshot(
          generation: 'generation-a',
          revision: revision,
          state: state,
        ),
        throwsArgumentError,
      );
    }
  });
}
