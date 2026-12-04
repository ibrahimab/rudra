import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies authoritative SDK filesystem capability composition.
void main() {
  group('FilesystemCapabilities', () {
    test('construction and scope resolution perform no filesystem I/O', () {
      final target = _RegularFileTarget();

      final sdk = FilesystemCapabilities(target: target);

      final scope = sdk.scope
          .compose(base: TargetPath('/workspace'))
          .include(TargetPath('/workspace/projects'))
          .include(TargetPath('/workspace/projects/frontend'))
          .exclude(TargetPath('/workspace/projects/cache'))
          .build();

      final effective = sdk.tree_shaking.shake(scope);

      expect(target.establish_count, 0);
      expect(effective.declarations.length, 2);

      expect(sdk.scope.path_semantics, same(target.path_semantics));

      expect(sdk.traversal.target, same(target));
    });

    test(
      'composes scope resolution and traversal through public APIs',
      () async {
        final target = _RegularFileTarget();

        final sdk = FilesystemCapabilities(target: target);

        final scope = sdk.scope.entire(
          base: TargetPath('/workspace/example.txt'),
        );

        final effective = sdk.tree_shaking.shake(scope);

        final observed = <FilesystemObservation>[];

        final result = await sdk.traversal.traverse(
          scope: effective,
          on_observation: observed.add,
        );

        expect(target.establish_count, 1);
        expect(target.dispose_count, 1);

        expect(result.status, TraversalStatus.completed);
        expect(result.coverage.is_complete, isTrue);
        expect(result.scope, same(effective));

        expect(observed.length, 1);

        expect(observed.single.entry!.path.value, '/workspace/example.txt');
      },
    );

    test('independent executions retain independent resources', () async {
      final target = _RegularFileTarget();

      final sdk = FilesystemCapabilities(target: target);

      final scope = sdk.tree_shaking.shake(
        sdk.scope.entire(base: TargetPath('/workspace/example.txt')),
      );

      final first = await sdk.traversal.traverse(
        scope: scope,
        on_observation: (_) {},
      );

      final second = await sdk.traversal.traverse(
        scope: scope,
        on_observation: (_) {},
      );

      expect(first.coverage.is_complete, isTrue);
      expect(second.coverage.is_complete, isTrue);

      expect(target.establish_count, 2);
      expect(target.dispose_count, 2);
      expect(first, isNot(same(second)));
    });
  });
}

/// Supplies a deterministic regular-file traversal target.
///
/// This fixture verifies SDK composition without depending
/// on a native operating-system implementation.
final class _RegularFileTarget implements TargetTraversal {
  /// Number of independent root establishment operations.
  int establish_count = 0;

  /// Number of independently disposed root resources.
  int dispose_count = 0;

  /// Target-native lexical semantics supplied to the SDK.
  @override
  final TargetPathSemantics path_semantics = const PosixTargetPathSemantics();

  /// Establishes an independent regular-file root at [path].
  ///
  /// The fixture acquires no native resources.
  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    establish_count++;

    return _RegularFileRoot(
      target: this,
      entry: FilesystemEntry(
        path: path,
        kind: FilesystemEntryKind.regularFile,
        metadata: FilesystemMetadata(
          logical_size_bytes: 64,
          identity: FilesystemIdentity(
            filesystem_id: 'fixture-filesystem',
            entry_id: path.value,
          ),
        ),
      ),
    );
  }
}

/// Represents one independently established fixture root.
final class _RegularFileRoot implements TraversalRoot {
  /// Creates a fixture root for [entry].
  ///
  /// [target] receives resource lifecycle accounting.
  _RegularFileRoot({required this.target, required this.entry});

  /// Target owning fixture execution accounting.
  final _RegularFileTarget target;

  /// Immutable established regular-file observation.
  @override
  final FilesystemEntry entry;

  /// Whether this root has been disposed.
  bool _disposed = false;

  /// Original requested fixture path.
  @override
  TargetPath get requested_path => entry.path;

  /// Established fixture path.
  @override
  TargetPath get established_path => entry.path;

  /// Regular-file roots do not provide directory enumeration.
  @override
  TraversalDirectory? get directory => null;

  /// The fixture retains no native directory resources.
  @override
  int get directory_resources => 0;

  /// Verifies that the fixture root remains active.
  @override
  Future<void> verify() async {
    if (_disposed) {
      throw StateError('The fixture root has been disposed.');
    }
  }

  /// Releases the independent fixture execution resource.
  ///
  /// Successful disposal is idempotent.
  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }

    _disposed = true;
    target.dispose_count++;
  }
}
