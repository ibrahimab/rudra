import 'package:rudra_analysis/rudra_analysis.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:test/test.dart';

/// Checks ranked artifact invariants and immutable retention of candidate files.
void main() {
  group('LargestFilesArtifact', () {
    test('defensively copies ranked files', () {
      final file = RankedFile(path: TargetPath('/file'), logical_size_bytes: 1);

      final source = [file];

      final artifact = LargestFilesArtifact(
        limit: 10,
        files: source,
        missing_logical_size_count: 0,
      );

      source.clear();

      expect(artifact.files, [file]);
      expect(artifact.files.clear, throwsUnsupportedError);
    });

    test('rejects invalid limits', () {
      expect(
        () => LargestFilesArtifact(
          limit: 0,
          files: [],
          missing_logical_size_count: 0,
        ),
        throwsArgumentError,
      );
    });

    test('rejects candidate counts exceeding the limit', () {
      expect(
        () => LargestFilesArtifact(
          limit: 1,
          files: [
            RankedFile(path: TargetPath('/a'), logical_size_bytes: 2),
            RankedFile(path: TargetPath('/b'), logical_size_bytes: 1),
          ],
          missing_logical_size_count: 0,
        ),
        throwsArgumentError,
      );
    });

    test('rejects negative incompleteness counts', () {
      expect(
        () => LargestFilesArtifact(
          limit: 1,
          files: [],
          missing_logical_size_count: -1,
        ),
        throwsArgumentError,
      );
    });

    test('rejects incorrectly ordered candidates', () {
      expect(
        () => LargestFilesArtifact(
          limit: 2,
          files: [
            RankedFile(path: TargetPath('/small'), logical_size_bytes: 1),
            RankedFile(path: TargetPath('/large'), logical_size_bytes: 2),
          ],
          missing_logical_size_count: 0,
        ),
        throwsArgumentError,
      );
    });

    test('rejects incorrectly ordered equal-size paths', () {
      expect(
        () => LargestFilesArtifact(
          limit: 2,
          files: [
            RankedFile(path: TargetPath('/b'), logical_size_bytes: 1),
            RankedFile(path: TargetPath('/a'), logical_size_bytes: 1),
          ],
          missing_logical_size_count: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('RankedFile', () {
    test('rejects negative logical size', () {
      expect(
        () => RankedFile(path: TargetPath('/file'), logical_size_bytes: -1),
        throwsArgumentError,
      );
    });

    test('rejects negative allocated size', () {
      expect(
        () => RankedFile(
          path: TargetPath('/file'),
          logical_size_bytes: 1,
          allocated_size_bytes: -1,
        ),
        throwsArgumentError,
      );
    });
  });
}
