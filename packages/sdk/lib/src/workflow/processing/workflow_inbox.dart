import 'workflow_processing_models.dart';

/// Read boundary for accepted workflow commands.
///
/// Implementations select pending commands in durable
/// submission order and decode their persisted payloads.
///
/// Reading a command does not claim or complete it.
///
/// During processing, read the next pending inbox command for the configured
/// durable scope. An empty inbox lets the processor report idle.
///
/// `inbox` is the WorkflowInbox configured by persistence for the trusted
/// owner.
///
/// Example:
/// ```dart
/// final pending = await inbox.next_pending(); // returns: PendingWorkflowCommand or null
/// final command = pending?.command;
/// ```
abstract interface class WorkflowInbox {
  /// Returns the next pending command, or null if empty.
  Future<PendingWorkflowCommand?> next_pending();
}
