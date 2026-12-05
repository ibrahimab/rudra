/// Immutable resource limits for one filesystem traversal.
///
/// Directory limits include supporting root descriptors.
/// The base directory has traversal depth zero.
///
/// Example:
/// ```dart
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void main() {
///   final budget = TraversalResourceBudget(
///     max_open_directories: 32,
///     max_directory_depth: 30,
///   ); // returns: TraversalResourceBudget
/// }
/// ```
final class TraversalResourceBudget {
  /// Default maximum number of concurrently owned directories.
  static const default_max_open_directories = 64;

  /// Default maximum directory traversal depth.
  static const default_max_directory_depth = 62;

  /// Creates immutable resource limits.
  ///
  /// [max_open_directories] must be positive.
  /// [max_directory_depth] must be non-negative.
  ///
  /// Throws [ArgumentError] for invalid limits.
  TraversalResourceBudget({
    this.max_open_directories = default_max_open_directories,
    this.max_directory_depth = default_max_directory_depth,
  }) {
    if (max_open_directories < 1 || max_directory_depth < 0) {
      throw ArgumentError('Invalid traversal resource budget.');
    }
  }

  /// Maximum concurrently held native directory resources.
  final int max_open_directories;

  /// Maximum depth at which a directory may be visited.
  final int max_directory_depth;

  /// Determines whether another directory resource may be acquired.
  ///
  /// [open_directories] includes all retained root resources.
  /// [depth] identifies the proposed directory's traversal depth.
  bool may_acquire({required int open_directories, required int depth}) {
    return open_directories < max_open_directories &&
        depth <= max_directory_depth;
  }
}
