/// Identifies the filesystem inspection operation associated with
/// a failure.
///
/// These values correspond to operations exposed by the
/// TargetInspector contract.
///
/// They are intended for diagnostics, error handling, and audit
/// observations without depending on CLI command names.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final operation = TargetInspectionOperation.listDirectory;
///   // returns: TargetInspectionOperation.listDirectory
///
///   print(operation.name); // prints: listDirectory
/// }
/// ```
enum TargetInspectionOperation {
  /// Discover available inspection capabilities for a target path.
  capabilitiesFor,

  /// Inspect a single filesystem entry.
  inspect,

  /// Enumerate the immediate children of a directory.
  listDirectory,

  /// Read the stored destination of a symbolic link.
  readSymbolicLink,

  /// Establish a verified filesystem traversal root.
  establishTraversalRoot,

  /// Verify native identity, containment or selection spelling.
  verifyTraversal,

  /// Open a verified immediate child directory.
  openTraversalDirectory,

  /// Release an owned native traversal resource.
  disposeTraversalResource,
}
