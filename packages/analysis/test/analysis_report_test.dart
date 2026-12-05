import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:test/test.dart';

/// Exercises typed artifact lookup and independent analytical completeness.
void main() {
  group('AnalysisReport', () {
    test('defensively copies artifacts and preserves composition order', () {
      const first = _Artifact(true);
      const second = _Artifact(false);

      final source = <AnalyticalArtifact>[first, second];

      final report = AnalysisReport(source);

      source.clear();

      expect(report.artifacts, [first, second]);
      expect(report.is_complete, isFalse);
    });

    test('artifact collections are immutable', () {
      final report = AnalysisReport([const _Artifact(true)]);

      expect(report.artifacts.clear, throwsUnsupportedError);
    });

    test('typed retrieval permits multiple artifacts of the same type', () {
      const first = _Artifact(true);
      const second = _Artifact(false);

      final report = AnalysisReport([
        first,
        LargestFilesAnalyzer().finalize(),
        second,
      ]);

      final artifacts = report.artifacts_of<_Artifact>();

      expect(artifacts, [first, second]);

      expect(report.artifacts_of<LargestFilesArtifact>().length, 1);

      expect(artifacts.clear, throwsUnsupportedError);
    });

    test('typed retrieval returns an empty collection when unmatched', () {
      final report = AnalysisReport([const _Artifact(true)]);

      expect(report.artifacts_of<LargestFilesArtifact>(), isEmpty);
    });

    test('derives completeness from every constituent artifact', () {
      final complete = AnalysisReport([
        const _Artifact(true),
        const _Artifact(true),
      ]);

      final incomplete = AnalysisReport([
        const _Artifact(true),
        const _Artifact(false),
      ]);

      expect(complete.is_complete, isTrue);
      expect(incomplete.is_complete, isFalse);
    });

    test('empty reports are complete', () {
      final report = AnalysisReport([]);

      expect(report.artifacts, isEmpty);
      expect(report.is_complete, isTrue);
    });
  });
}

/// Supplies immutable analytical completeness for report tests.
final class _Artifact implements AnalyticalArtifact {
  /// Creates an artifact with the supplied [is_complete] state.
  const _Artifact(this.is_complete);

  @override
  final bool is_complete;
}
