import 'package:rudra_events/rudra_state.dart';

import '../filesystem/messaging/filesystem_messaging_module.dart';
import '../prune/prune_service.dart';
import '../scan/capture/scan_capture_schema.dart';
import '../scan/scan_service.dart';
import '../state/messaging/serialization/rudra_state_codec.dart';
import '../state/messaging/serialization/state_slice_codec.dart';
import '../state/messaging/state_messaging_module.dart';
import '../state/messaging/subscription/state_subscription_messaging_module.dart';
import '../workflow/messaging/serialization/workflows_state_codec.dart';
import '../workflow/messaging/workflow_messaging_module.dart';
import '../workflow/workflow_runtime.dart';
import 'application_messaging_module.dart';

/// Returns the messaging modules enabled in standard Rudra.
///
/// [scan_capture_schema] configures versioned terminal scan batches.
/// [state_codec] optionally supplies an explicit state composition shared by
/// reads and deliveries. The default comes from [standard_state_codec] with
/// the supplied [workflow_runtime] or the standard workflow runtime.
///
/// Feature composition is explicit and deterministic.
///
/// Each invocation returns an independent collection of modules
/// without acquiring communication resources or executing
/// application operations.
///
/// Example:
/// ```dart
/// final runtime = WorkflowRuntime.standard();
///
/// final modules = standard_messaging_modules(workflow_runtime: runtime);
/// // returns: List<ApplicationMessagingModule>
///
/// final codecs = create_application_message_codecs(modules: modules);
/// // returns: MessageCodecRegistry
/// ```
List<ApplicationMessagingModule> standard_messaging_modules({
  WorkflowRuntime? workflow_runtime,
  RudraStateCodec? state_codec,
  ScanCaptureSchema? scan_capture_schema,
}) {
  final codec =
      state_codec ?? standard_state_codec(workflow_runtime: workflow_runtime);
  return [
    const FilesystemMessagingModule(),
    ScanMessagingModule(capture_schema: scan_capture_schema),
    const PruneMessagingModule(),
    const WorkflowMessagingModule(),
    StateMessagingModule(state_codec: codec),
    StateSubscriptionMessagingModule(state_codec: codec),
  ];
}

/// Composes the standard workflow codec with [additional_state_codecs].
///
/// [workflow_runtime] supplies workflow snapshot configuration and defaults
/// to the standard workflow runtime. Every registered slice is required on
/// both sides of connected state exchange.
///
/// Throws [StateError] for conflicting registrations or incomplete workflow
/// snapshot serialization. Composition acquires no resources.
RudraStateCodec standard_state_codec({
  WorkflowRuntime? workflow_runtime,
  Iterable<StateSliceCodec<StateSlice>> additional_state_codecs = const [],
}) => RudraStateCodec(
  codecs: [
    WorkflowsStateCodec(runtime: workflow_runtime ?? WorkflowRuntime.standard())
        .slice_codec,
    ...additional_state_codecs,
  ],
);
