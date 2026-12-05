import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises standalone scanning composition from scope resolution to finalized
/// analytical artifacts.
void main() {
  group('Filesystem analysis composition', () {
    test('multiple analyzers consume one traversal', () async {
      final target = _Target({'small': 10, 'medium': 20, 'large': 30});

      final filesystem = FilesystemCapabilities(target: target);

      final scope = filesystem.tree_shaking.shake(
        filesystem.scope.entire(base: TargetPath('/workspace')),
      );

      final orchestrator = AnalyzerOrchestrator([
        LargestFilesAnalyzer(limit: 1),
        LargestFilesAnalyzer(limit: 2),
      ]);

      final traversal = await filesystem.traversal.traverse(
        scope: scope,
        on_observation: orchestrator.analyze,
      );

      expect(traversal.status, TraversalStatus.completed);
      expect(traversal.coverage.is_complete, isTrue);

      expect(target.establish_count, 1);
      expect(target.inspection_count, 3);
      expect(target.disposal_count, 1);

      final report = orchestrator.finalize();

      final artifacts = report.artifacts_of<LargestFilesArtifact>();

      expect(artifacts.length, 2);

      expect(artifacts.first.files.map((file) => file.path.value), [
        '/workspace/large',
      ]);

      expect(artifacts.last.files.map((file) => file.path.value), [
        '/workspace/large',
        '/workspace/medium',
      ]);

      expect(report.is_complete, isTrue);
    });

    test('distinguishes partial traversal coverage from analysis', () async {
      final target = _Target(
        {'accessible': 10, 'inaccessible': 20},
        failed_names: {'inaccessible'},
      );

      final filesystem = FilesystemCapabilities(target: target);

      final scope = filesystem.tree_shaking.shake(
        filesystem.scope.entire(base: TargetPath('/workspace')),
      );

      final orchestrator = AnalyzerOrchestrator([LargestFilesAnalyzer()]);

      final traversal = await filesystem.traversal.traverse(
        scope: scope,
        on_observation: orchestrator.analyze,
      );

      expect(traversal.status, TraversalStatus.completed);
      expect(traversal.coverage.is_complete, isFalse);
      expect(traversal.coverage.issue_count, 1);

      final report = orchestrator.finalize();

      expect(report.is_complete, isTrue);

      expect(
        report
            .artifacts_of<LargestFilesArtifact>()
            .single
            .files
            .single
            .path
            .value,
        '/workspace/accessible',
      );

      expect(target.disposal_count, 1);
    });

    test('complete traversal may produce incomplete analysis', () async {
      final target = _Target({'known': 10, 'unknown': null});

      final filesystem = FilesystemCapabilities(target: target);

      final scope = filesystem.tree_shaking.shake(
        filesystem.scope.entire(base: TargetPath('/workspace')),
      );

      final orchestrator = AnalyzerOrchestrator([LargestFilesAnalyzer()]);

      final traversal = await filesystem.traversal.traverse(
        scope: scope,
        on_observation: orchestrator.analyze,
      );

      expect(traversal.status, TraversalStatus.completed);
      expect(traversal.coverage.is_complete, isTrue);

      final report = orchestrator.finalize();

      expect(report.is_complete, isFalse);

      final artifact = report.artifacts_of<LargestFilesArtifact>().single;

      expect(artifact.files.length, 1);
      expect(artifact.missing_logical_size_count, 1);
    });
  });
}

/// Supplies a deterministic directory target for capability composition.
///
/// Contains only immediate regular-file children and supports
/// injected inspection failures.
final class _Target implements TargetTraversal {
  /// Creates a target containing [files] and optional [failed_names].
  ///
  /// File values describe optional logical sizes.
  _Target(this.files, {this.failed_names = const {}});

  /// Synthetic file sizes by immediate child name.
  final Map<String, int?> files;

  /// Child names whose inspection must fail.
  final Set<String> failed_names;

  /// Number of root establishment operations.
  int establish_count = 0;

  /// Number of immediate child inspections.
  int inspection_count = 0;

  /// Number of independently disposed roots.
  int disposal_count = 0;

  @override
  final TargetPathSemantics path_semantics = const PosixTargetPathSemantics();

  /// Establishes an independent synthetic root at [path].
  ///
  /// Acquires no native filesystem resources.
  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    establish_count++;

    final entry = FilesystemEntry(
      path: path,
      kind: FilesystemEntryKind.directory,
      metadata: FilesystemMetadata(
        identity: FilesystemIdentity(
          filesystem_id: 'fixture-volume',
          entry_id: path.value,
        ),
      ),
    );

    return _Root(this, _Directory(this, entry));
  }
}

/// Owns the synthetic root's directory resource.
final class _Root implements TraversalRoot {
  /// Creates a root borrowing [target] for execution accounting
  /// and owning [directory].
  _Root(this.target, this.directory);

  /// Target recording resource lifecycle evidence.
  final _Target target;

  @override
  final _Directory directory;

  /// Whether this root has been disposed.
  bool _disposed = false;

  @override
  FilesystemEntry get entry => directory.entry;

  @override
  TargetPath get requested_path => entry.path;

  @override
  TargetPath get established_path => entry.path;

  @override
  int get directory_resources => 1;

  /// Verifies the synthetic resource remains active.
  @override
  Future<void> verify() async {
    if (_disposed) {
      throw StateError('Root has been disposed.');
    }
  }

  /// Releases the owned directory and records root disposal.
  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }

    _disposed = true;

    await directory.dispose();

    target.disposal_count++;
  }
}

/// Provides incremental observations of synthetic directory children.
final class _Directory implements TraversalDirectory {
  /// Creates a directory for [entry] using [target]'s fixture files.
  _Directory(this.target, this.entry) : _names = target.files.keys.iterator;

  /// Borrowed target supplying observations and execution accounting.
  final _Target target;

  @override
  final FilesystemEntry entry;

  /// Incremental directory enumeration cursor.
  final Iterator<String> _names;

  /// Whether the synthetic resource has been disposed.
  bool _disposed = false;

  /// Verifies synthetic declaration names.
  @override
  Future<void> verify_declared_names(Iterable<String> names) async {
    _require_open();
  }

  /// Returns the next synthetic child name or null at EOF.
  @override
  Future<String?> next_name() async {
    _require_open();

    return _names.moveNext() ? _names.current : null;
  }

  /// Returns an immutable observation of [name].
  ///
  /// Injected failures propagate as typed inspection exceptions.
  @override
  Future<FilesystemEntry> inspect_child(String name) async {
    _require_open();

    target.inspection_count++;

    final path = target.path_semantics.child(entry.path, name);

    if (target.failed_names.contains(name)) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.permissionDenied,
        operation: TargetInspectionOperation.inspect,
        path: path,
        message: 'Injected inspection failure.',
      );
    }

    return FilesystemEntry(
      path: path,
      kind: FilesystemEntryKind.regularFile,
      metadata: FilesystemMetadata(
        logical_size_bytes: target.files[name],
        identity: FilesystemIdentity(
          filesystem_id: 'fixture-volume',
          entry_id: path.value,
        ),
      ),
    );
  }

  /// Rejects directory acquisition because this fixture has no
  /// directory descendants.
  @override
  Future<TraversalDirectory> open_directory(
    String name, {
    required FilesystemEntry expected,
  }) async {
    throw StateError('Fixture contains no child directories.');
  }

  /// Releases this synthetic directory.
  @override
  Future<void> dispose() async {
    _disposed = true;
  }

  /// Throws [StateError] after resource disposal.
  void _require_open() {
    if (_disposed) {
      throw StateError('Directory has been disposed.');
    }
  }
}
