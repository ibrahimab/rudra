import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Expected reasons for omitting filesystem entries.
///
/// Example
///
/// A traversal encountering another filesystem records an expected exclusion,
/// leaving target coverage distinct from analytical completeness.
enum TraversalExclusionReason {
  /// The effective scope excludes the entry.
  selection,

  /// The entry belongs to another filesystem.
  filesystemBoundary,
}

/// Immutable evidence of an expected traversal exclusion.
///
/// Expected exclusions do not independently reduce coverage.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void main() {
///   final exclusion = TraversalExclusion(
///     path: TargetPath('/workspace/cache'),
///     reason: TraversalExclusionReason.selection,
///   ); // returns: TraversalExclusion
/// }
/// ```
final class TraversalExclusion {
  /// Creates an exclusion for [path] with a typed [reason].
  const TraversalExclusion({required this.path, required this.reason});

  /// Encountered excluded entry or branch.
  final TargetPath path;

  /// Reason the entry was intentionally omitted.
  final TraversalExclusionReason reason;
}
