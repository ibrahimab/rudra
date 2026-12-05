import 'entry_traversal_policy.dart';
import 'filesystem_boundary_policy.dart';
import 'traversal_resource_budget.dart';

/// Immutable composition of filesystem traversal policies.
///
/// Boundary and entry-kind safeguards are mandatory.
/// Resource configuration cannot disable these safeguards.
///
/// Example:
/// ```dart
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void main() {
///   final policy = TraversalPolicy(
///     resources: TraversalResourceBudget(max_open_directories: 32),
///     diagnostic_limit: 16,
///   ); // returns: TraversalPolicy
/// }
/// ```
final class TraversalPolicy {
  /// Default maximum retained samples per diagnostic category.
  static const default_diagnostic_limit = 32;

  /// Default checkpoint interval between event-loop yields.
  static const default_yield_interval = 32;

  /// Creates filesystem traversal configuration.
  ///
  /// [resources] optionally supplies explicit directory limits.
  /// [diagnostic_limit] bounds retained issue and exclusion samples.
  /// [yield_interval] bounds consecutive cooperative checkpoints
  /// before yielding to the event loop.
  ///
  /// Throws [ArgumentError] for negative diagnostic limits or
  /// non-positive yield intervals.
  TraversalPolicy({
    TraversalResourceBudget? resources,
    this.diagnostic_limit = default_diagnostic_limit,
    this.yield_interval = default_yield_interval,
  }) : resources = resources ?? TraversalResourceBudget() {
    if (diagnostic_limit < 0 || yield_interval < 1) {
      throw ArgumentError('Invalid traversal policy limits.');
    }
  }

  /// Configured directory resource budget.
  final TraversalResourceBudget resources;

  /// Maximum retained samples for issues and exclusions respectively.
  final int diagnostic_limit;

  /// Cooperative event-loop yield interval.
  final int yield_interval;

  /// Mandatory established-filesystem boundary policy.
  final FilesystemBoundaryPolicy boundary = const FilesystemBoundaryPolicy();

  /// Mandatory filesystem entry policy.
  final EntryTraversalPolicy entries = const EntryTraversalPolicy();
}
