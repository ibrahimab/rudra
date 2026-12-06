import '../workflow_identity.dart';
import 'workflow_processing_models.dart';

/// Supplies identities for workflow command processing.
///
/// Implementations obtain OS-user identity through a trusted
/// platform or application composition boundary.
///
/// A submission scope is not automatically an OS-user identity.
///
/// An identity is only proposed until the workflow committer
/// durably establishes it.
///
/// When processing Start, obtain the workflow identity using the trusted owner
/// and immutable target binding carried by that submission.
///
/// `provider` is the trusted owner's WorkflowIdentityProvider. `submission`
/// is the accepted Start command returned by the workflow inbox.
///
/// Example:
/// ```dart
/// final identity = await provider.propose_identity(submission); // returns: WorkflowIdentity
/// final target = (id: identity.target_id, root: identity.root);
/// ```
abstract interface class WorkflowIdentityProvider {
  /// Proposes an identity for a pending workflow command.
  ///
  /// A retry may propose another workflow identifier.
  /// Durable identity is determined by successful commitment.
  Future<WorkflowIdentity> propose_identity(PendingWorkflowCommand submission);
}
