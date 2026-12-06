/// Represents the immutable, finalized outcome of an analyzer.
///
/// An analytical artifact describes the interpretation of supplied
/// filesystem observations. It does not represent traversal coverage,
/// scan execution state or cleanup authorization.
///
/// Implementations must expose immutable analytical results.
///
/// A largest-files artifact is incomplete when an observed regular file's
/// logical size was unavailable.
///
/// Example:
/// ```dart
/// final artifact = LargestFilesArtifact(
///   limit: 1,
///   files: [],
///   missing_logical_size_count: 1,
/// );
/// assert(!artifact.is_complete);
/// ```
abstract interface class AnalyticalArtifact {
  /// Whether the supplied successful observations contained
  /// sufficient information to answer the analytical question.
  ///
  /// This property does not establish that the filesystem scope
  /// was completely traversed.
  bool get is_complete;
}
