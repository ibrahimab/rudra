import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_tree_shaking/rudra_tree_shaking.dart';

/// Deterministic filesystem traversal fixture.
///
/// Records native capability operations and resource ownership.
/// Allows individual failure conditions to be injected without
/// depending on an actual operating system.
///
/// Use in this test library with its fixture declarations in scope.
///
/// ```dart
/// Future<void> exercise_fixture() async {
///   final fixture = TraversalFixture({
///     '/workspace': FilesystemEntryKind.directory,
///     '/workspace/file': FilesystemEntryKind.regularFile,
///   }); // returns: TraversalFixture
///
///   final root = await fixture.establish_root(
///     TargetPath('/workspace'),
///     directory_budget: 8,
///   ); // returns: TraversalRoot
///
///   await root.dispose();
/// }
/// ```
final class TraversalFixture implements TargetTraversal {
  /// Creates a fixture from known filesystem [entries].
  ///
  /// [foreign_paths] identifies entries on another filesystem.
  /// [unknown_paths] identifies entries with unavailable identity.
  /// [inspection_failures] and [open_failures] inject typed failures.
  /// [enumeration_fail_after] injects failures after a specified
  /// number of successful directory names.
  /// [disposal_failures] identifies resources whose release fails.
  TraversalFixture(
    this.entries, {
    this.foreign_paths = const {},
    this.unknown_paths = const {},
    this.inspection_failures = const {},
    this.open_failures = const {},
    this.enumeration_fail_after = const {},
    this.disposal_failures = const {},
  });

  /// Filesystem entry kinds by absolute path.
  final Map<String, FilesystemEntryKind> entries;

  /// Paths belonging to another filesystem.
  final Set<String> foreign_paths;

  /// Paths with unavailable identity information.
  final Set<String> unknown_paths;

  /// Injected individual inspection failures.
  final Map<String, TargetInspectionErrorCode> inspection_failures;

  /// Injected directory acquisition failures.
  final Map<String, TargetInspectionErrorCode> open_failures;

  /// Directory enumeration failure positions.
  final Map<String, int> enumeration_fail_after;

  /// Paths whose native directory disposal fails.
  final Set<String> disposal_failures;

  /// Ordered record of native capability operations.
  final List<String> calls = [];

  /// Number of currently retained directory resources.
  int open_directories = 0;

  /// Maximum concurrent directory ownership observed.
  int peak_open_directories = 0;

  /// Whether root disposal has been attempted.
  bool root_disposal_attempted = false;

  /// Lexical filesystem semantics used by the fixture.
  @override
  TargetPathSemantics get path_semantics => const PosixTargetPathSemantics();

  /// Establishes an instrumented root.
  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    calls.add('establish:${path.value}');

    final entry = observe(path);

    if (entry.kind != FilesystemEntryKind.directory &&
        entry.kind != FilesystemEntryKind.regularFile) {
      throw failure(
        path,
        TargetInspectionErrorCode.unsupportedRootKind,
        TargetInspectionOperation.establishTraversalRoot,
      );
    }

    if (entry.metadata.identity == null) {
      throw failure(
        path,
        TargetInspectionErrorCode.identityUnavailable,
        TargetInspectionOperation.establishTraversalRoot,
      );
    }

    final directory = entry.kind == FilesystemEntryKind.directory
        ? acquire(entry)
        : null;

    return _FixtureRoot(this, entry, directory);
  }

  /// Constructs the fixture observation at [path].
  ///
  /// Missing entries and configured failures propagate.
  FilesystemEntry observe(TargetPath path) {
    final injected = inspection_failures[path.value];

    if (injected != null) {
      throw failure(path, injected, TargetInspectionOperation.inspect);
    }

    final kind = entries[path.value];

    if (kind == null) {
      throw failure(
        path,
        TargetInspectionErrorCode.notFound,
        TargetInspectionOperation.inspect,
      );
    }

    return FilesystemEntry(
      path: path,
      kind: kind,
      metadata: FilesystemMetadata(
        identity: unknown_paths.contains(path.value)
            ? null
            : FilesystemIdentity(
                filesystem_id: foreign_paths.contains(path.value)
                    ? 'foreign'
                    : 'local',
                entry_id: path.value,
              ),
      ),
    );
  }

  /// Returns immediate child names of [directory].
  List<String> children(TargetPath directory) {
    return entries.keys
        .map(TargetPath.new)
        .where((path) => path_semantics.is_ancestor(directory, path))
        .map((path) => path_semantics.relative_components(directory, path))
        .where((components) => components.length == 1)
        .map((components) => components.single)
        .toList();
  }

  /// Acquires an instrumented directory resource for [entry].
  TraversalDirectory acquire(FilesystemEntry entry) {
    open_directories++;

    if (open_directories > peak_open_directories) {
      peak_open_directories = open_directories;
    }

    return _FixtureDirectory(this, entry);
  }

  /// Creates a typed fixture failure.
  TargetInspectionException failure(
    TargetPath path,
    TargetInspectionErrorCode code,
    TargetInspectionOperation operation,
  ) {
    return TargetInspectionException(
      code: code,
      operation: operation,
      path: path,
      message: 'Injected traversal fixture failure.',
    );
  }
}

/// Instrumented traversal root owning its optional directory.
final class _FixtureRoot implements TraversalRoot {
  /// Creates a root for [entry] and its owned [directory].
  _FixtureRoot(this.fixture, this.entry, this.directory);

  /// Fixture providing operation accounting.
  final TraversalFixture fixture;

  /// Established root observation.
  @override
  final FilesystemEntry entry;

  /// Root-owned directory resource.
  @override
  final TraversalDirectory? directory;

  /// Requested fixture path.
  @override
  TargetPath get requested_path => entry.path;

  /// Established fixture path.
  @override
  TargetPath get established_path => entry.path;

  /// Number of directory resources owned by the root.
  @override
  int get directory_resources => directory == null ? 0 : 1;

  /// Records root verification.
  @override
  Future<void> verify() async {
    fixture.calls.add('verify-root:${entry.path.value}');
  }

  /// Attempts to dispose the owned root resource.
  @override
  Future<void> dispose() async {
    fixture.root_disposal_attempted = true;

    fixture.calls.add('dispose-root:${entry.path.value}');

    await directory?.dispose();
  }
}

/// Instrumented directory resource for a fixture entry.
final class _FixtureDirectory implements TraversalDirectory {
  /// Creates an acquired directory for [entry].
  _FixtureDirectory(this.fixture, this.entry);

  /// Fixture supplying native capability behavior.
  final TraversalFixture fixture;

  /// Established directory observation.
  @override
  final FilesystemEntry entry;

  /// Position of the next native enumeration result.
  int _position = 0;

  /// Whether directory disposal has been attempted.
  bool _disposed = false;

  /// Records declaration spelling verification.
  @override
  Future<void> verify_declared_names(Iterable<String> names) async {
    for (final name in names) {
      fixture.calls.add('verify-name:${entry.path.value}/$name');
    }
  }

  /// Returns the next immediate fixture child name.
  @override
  Future<String?> next_name() async {
    fixture.calls.add('enumerate:${entry.path.value}');

    final fail_after = fixture.enumeration_fail_after[entry.path.value];

    if (fail_after != null && _position >= fail_after) {
      throw fixture.failure(
        entry.path,
        TargetInspectionErrorCode.ioFailure,
        TargetInspectionOperation.listDirectory,
      );
    }

    final names = fixture.children(entry.path);

    if (_position >= names.length) {
      return null;
    }

    return names[_position++];
  }

  /// Inspects and records one immediate fixture child.
  @override
  Future<FilesystemEntry> inspect_child(String name) async {
    final path = fixture.path_semantics.child(entry.path, name);

    fixture.calls.add('inspect:${path.value}');

    return fixture.observe(path);
  }

  /// Acquires and records a fixture child directory.
  @override
  Future<TraversalDirectory> open_directory(
    String name, {
    required FilesystemEntry expected,
  }) async {
    final path = fixture.path_semantics.child(entry.path, name);

    fixture.calls.add('open:${path.value}');

    final injected = fixture.open_failures[path.value];

    if (injected != null) {
      throw fixture.failure(
        path,
        injected,
        TargetInspectionOperation.openTraversalDirectory,
      );
    }

    final observed = fixture.observe(path);

    if (observed.metadata.identity != expected.metadata.identity ||
        observed.kind != FilesystemEntryKind.directory) {
      throw fixture.failure(
        path,
        TargetInspectionErrorCode.identityChanged,
        TargetInspectionOperation.openTraversalDirectory,
      );
    }

    return fixture.acquire(observed);
  }

  /// Releases or deliberately fails to release the fixture resource.
  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }

    _disposed = true;

    fixture.calls.add('dispose:${entry.path.value}');

    if (fixture.disposal_failures.contains(entry.path.value)) {
      throw fixture.failure(
        entry.path,
        TargetInspectionErrorCode.resourceDisposalFailed,
        TargetInspectionOperation.disposeTraversalResource,
      );
    }

    fixture.open_directories--;
  }
}

/// Resolves an entire-base scope for [fixture].
EffectiveScope entire_scope(
  TraversalFixture fixture, {
  String base = '/workspace',
}) {
  return const TreeShaker().shake(
    RequestedScope.entire(
      base: TargetPath(base),
      path_semantics: fixture.path_semantics,
    ),
  );
}

/// Resolves explicit [selections] for a fixture filesystem.
EffectiveScope selected_scope(
  TraversalFixture fixture,
  Iterable<ScopeSelection> selections, {
  String base = '/workspace',
}) {
  return const TreeShaker().shake(
    RequestedScope.explicit(
      base: TargetPath(base),
      path_semantics: fixture.path_semantics,
      selections: selections,
    ),
  );
}
