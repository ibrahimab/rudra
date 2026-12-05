import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Outcome of evaluating the established filesystem boundary.
///
/// Example
///
/// When the child's filesystem identity differs from the verified root,
/// traversal excludes it before opening the branch.
enum FilesystemBoundaryDecision {
  /// The entry belongs to the established filesystem.
  withinBoundary,

  /// The entry belongs to another filesystem.
  foreignFilesystem,

  /// Required native identity information is unavailable.
  unknownIdentity,
}

/// Enforces the established base filesystem boundary.
///
/// Filesystem identity values remain opaque to this policy.
/// Unknown identity is not treated as verified containment.
///
/// Use the identity captured with the established root and the identity
/// observed for the entry.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void compare_filesystems(
///   FilesystemEntry entry,
///   FilesystemIdentity base_identity,
/// ) {
///   const policy = FilesystemBoundaryPolicy(); // returns: FilesystemBoundaryPolicy
///
///   final decision = policy.evaluate(
///     entry: entry,
///     base_identity: base_identity,
///   ); // returns: FilesystemBoundaryDecision
/// }
/// ```
final class FilesystemBoundaryPolicy {
  /// Creates the mandatory single-filesystem policy.
  const FilesystemBoundaryPolicy();

  /// Evaluates [entry] against [base_identity].
  ///
  /// Returns a typed boundary decision without inspecting
  /// additional filesystem metadata.
  FilesystemBoundaryDecision evaluate({
    required FilesystemEntry entry,
    required FilesystemIdentity base_identity,
  }) {
    final identity = entry.metadata.identity;

    if (identity == null) {
      return FilesystemBoundaryDecision.unknownIdentity;
    }

    return identity.filesystem_id == base_identity.filesystem_id
        ? FilesystemBoundaryDecision.withinBoundary
        : FilesystemBoundaryDecision.foreignFilesystem;
  }
}
