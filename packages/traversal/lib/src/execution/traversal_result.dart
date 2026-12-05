import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../coverage/traversal_coverage.dart';
import '../policies/traversal_policy.dart';

/// Terminal outcomes of an individual filesystem traversal.
///
/// Example
///
/// A completed traversal can carry partial coverage. A cancelled traversal
/// leaves the analyzer owner responsible for discarding unfinished results.
enum TraversalStatus {
  /// Traversal finished, possibly with partial coverage.
  completed,

  /// Cancellation was observed and resources were released.
  cancelled,
}

/// Immutable terminal result of a filesystem traversal.
///
/// Fatal execution and resource disposal failures propagate
/// as exceptions rather than successful terminal results.
///
/// Use the result of awaiting a traversal execution through resource release.
///
/// ```dart
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void report_result(TraversalResult result) {
///   if (result.status == TraversalStatus.completed) {
///     print(result.coverage.is_complete);
///     // prints: whether this completed traversal covered its requested scope
///   }
/// }
/// ```
final class TraversalResult {
  /// Creates a terminal traversal result.
  ///
  /// [status] describes the execution outcome.
  /// [scope] identifies the effective requested coverage.
  /// [policy] identifies the applied traversal configuration.
  /// [established_base] and [base_identity] may be absent when
  /// cancellation preceded successful root establishment.
  /// [coverage] contains the immutable execution coverage.
  const TraversalResult({
    required this.status,
    required this.scope,
    required this.policy,
    required this.established_base,
    required this.base_identity,
    required this.coverage,
  });

  /// Terminal traversal execution status.
  final TraversalStatus status;

  /// Immutable effective filesystem scope.
  final EffectiveScope scope;

  /// Applied traversal configuration.
  final TraversalPolicy policy;

  /// Established native base location, when available.
  final TargetPath? established_base;

  /// Verified base filesystem identity, when available.
  final FilesystemIdentity? base_identity;

  /// Coverage accumulated during traversal.
  final TraversalCoverage coverage;
}
