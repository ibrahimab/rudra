/// Public workflow domain and application capabilities.
library;

/// Workflow identity.
export 'workflow_identity.dart';

/// Immutable lifecycle and typed domain slice contracts.
export 'states/workflow_lifecycle.dart';
export 'states/workflow_slice.dart';
export 'states/workflow_snapshot.dart';
export 'states/workflows_state.dart';
export 'messaging/serialization/workflows_state_codec.dart';

/// Domain events.

export 'events/workflow_event.dart';
export 'events/workflow_start_event.dart';
export 'events/workflow_started_event.dart';
export 'events/workflow_ended_event.dart';
export 'events/workflow_stop_event.dart';

/// Submission contracts.
export 'event_manager.dart';
export 'event_submission_store.dart';
export 'event_submission_receipt.dart';
export 'event_submission_exception.dart';

/// Single immutable workflow snapshot and lifecycle engine.

/// Workflow state machine.
export 'workflow_state_machine.dart';
export 'workflow_transition_exception.dart';
export 'workflow_runtime.dart';

/// Extension contracts and module registration.
export 'transitions/workflow_outcome_transition.dart';
export 'transitions/workflow_slice_reducer.dart';

export 'behaviors/workflow_behavior.dart';
export 'behaviors/workflow_command_validation_exception.dart';

export 'modules/workflow_module.dart';
export 'modules/workflow_module_registry.dart';
export 'modules/lifecycle_workflow_module.dart';

/// Registry-driven event serialization.
export 'serialization/workflow_event_serializer.dart';
export 'serialization/workflow_event_codec.dart';

/// Feature-owned typed slice serialization.
export 'serialization/slices/workflow_slice_codec.dart';
export 'serialization/slices/registered_workflow_slice_codec.dart';

/// Durable workflow processing contracts.
/// Workflow processing contracts and orchestration.
export 'processing/workflow_processing_models.dart';
export 'processing/workflow_inbox.dart';
export 'processing/workflow_identity_provider.dart';
export 'processing/workflow_committer.dart';
export 'processing/workflow_processor.dart';
export 'processing/workflow_commit_exception.dart';
export 'processing/workflow_submission_resolution.dart';
export 'processing/workflow_processing_result.dart';
export 'processing/workflow_quarantine.dart';

/// Owner-scoped portable workflow application and persistence contracts.
export 'application/workflow_application.dart';
export 'application/workflow_application_persistence.dart';

/// Durable application operation outcomes.
export 'application/outcomes/workflow_operation_outcome.dart';

/// Host-backed workflow application service.
export 'services/workflow_service.dart';

/// Committed-change publication and observation contracts.
export 'observation/workflow_commit_channel.dart';
export 'observation/workflow_state_observer.dart' show WorkflowStateObservation;

/// Read-only workflow history and restoration.
export 'reading/workflow_history_store.dart';
export 'reading/workflow_state_reader.dart';

/// Workflow application messaging contracts.
export 'messaging/workflow_messaging.dart';
