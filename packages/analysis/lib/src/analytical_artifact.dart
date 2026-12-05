/// Represents the immutable, finalized outcome of an analyzer.
///
/// An analytical artifact describes the interpretation of supplied
/// filesystem observations. It does not represent traversal coverage,
/// scan execution state or cleanup authorization.
///
/// Implementations must expose immutable analytical results.
///
/// Example:
/// ```dart
/// import 'package:rudra_analysis/rudra_analysis.dart';
///
/// void main() {
///   final analyzer = LargestFilesAnalyzer(limit: 1);
///
///   final artifact = analyzer.finalize();
///
///   if (!artifact.is_complete) {
///     print('Some required analytical information was unavailable.');
///   }
/// }
/// ```
abstract interface class AnalyticalArtifact {
  /// Whether the supplied successful observations contained
  /// sufficient information to answer the analytical question.
  ///
  /// This property does not establish that the filesystem scope
  /// was completely traversed.
  bool get is_complete;
}
