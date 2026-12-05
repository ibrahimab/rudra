import '../path/target_path_semantics.dart';
import '../target_path.dart';
import 'traversal_root.dart';

/// Supplies verified native filesystem traversal resources.
///
/// Implementations establish filesystem roots and provide
/// descriptor-relative inspection capabilities.
///
/// Implementations do not resolve selections, perform recursive
/// traversal or execute analytical operations.
///
/// Supply the adapter selected for the target. An opened root owns native
/// resources and must be released.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// Future<void> main() async {
///   Future<void> open_root(TargetTraversal target) async {
///     final root = await target.establish_root(
///       TargetPath('/workspace'),
///       directory_budget: 64,
///     ); // returns: TraversalRoot
///
///     try {
///       await root.verify();
///       print(root.entry.metadata.identity);
///       // prints: the established root’s observed filesystem identity or null
///     } finally {
///       await root.dispose();
///     }
///   }
/// }
/// ```
abstract interface class TargetTraversal {
  /// Target-native lexical path semantics.
  TargetPathSemantics get path_semantics;

  /// Establishes a verified filesystem root at [path].
  ///
  /// [directory_budget] limits concurrently acquired native
  /// directory resources, including establishment resources.
  ///
  /// Supports directory and regular-file roots. Final symbolic
  /// links and other root entry kinds must be rejected.
  ///
  /// Returns an owned root with verified filesystem identity.
  /// Ownership transfers to the caller.
  ///
  /// Throws a typed inspection exception when establishment
  /// cannot be completed. Failed acquisition must release
  /// acquired resources or explicitly report disposal failure.
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  });
}
