import 'package:rudra_sdk/rudra_sdk.dart';

/// Builds a workflow-only snapshot from the fixture's [workflows] value.
RudraState workflow_state(WorkflowsState workflows) => RudraState(
  required_slices: [WorkflowsState.key],
  slices: [StateSliceBinding(key: WorkflowsState.key, value: workflows)],
);
