import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../mac_os_inspection_mapper.dart';
import 'darwin_name_reader.dart';
import 'darwin_traversal_resource.dart';
import 'mac_os_traversal_anchor.dart';
import 'mac_os_traversal_root.dart';
import 'mac_os_traversal_verifier.dart';

/// Supplies verified native macOS filesystem traversal resources.
///
/// Supports absolute directory and regular-file roots.
/// Final symbolic-link roots are rejected.
///
/// Ancestor aliases may be resolved during explicit base
/// establishment. Descendant access is descriptor-relative
/// and never follows discovered symbolic links.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
///
/// Future<void> main() async {
///   final target = MacOsTargetTraversal(); // returns: MacOsTargetTraversal
///
///   final root = await target.establish_root(
///     TargetPath('/workspace'),
///     directory_budget: 64,
///   ); // returns: TraversalRoot
///
///   try {
///     print(root.entry.metadata.identity);
///     // prints: the established root’s observed filesystem identity or null
///   } finally {
///     await root.dispose();
///   }
/// }
/// ```
final class MacOsTargetTraversal implements TargetTraversal {
  /// Creates an inactive native traversal capability.
  ///
  /// Intrinsic native dependencies are initialized lazily.
  /// Construction performs no filesystem traversal.
  MacOsTargetTraversal();

  /// Native filesystem identity and acquisition verification.
  late final MacOsTraversalVerifier _verifier = MacOsTraversalVerifier();

  /// Native declaration spelling verification capability.
  late final DarwinNameReader _name_reader = DarwinNameReader();

  /// Target-native lexical path interpretation.
  @override
  TargetPathSemantics get path_semantics => const PosixTargetPathSemantics();

  /// Establishes a verified root at [path].
  ///
  /// [directory_budget] bounds concurrently acquired native
  /// resources throughout root establishment.
  ///
  /// Returns an independently owned traversal root.
  ///
  /// Failed establishment releases all acquired resources or
  /// reports an explicit resource disposal failure.
  @override
  Future<TraversalRoot> establish_root(
    TargetPath path, {
    required int directory_budget,
  }) async {
    const operation = TargetInspectionOperation.establishTraversalRoot;

    return MacOsInspectionMapper.perform(path, operation, () {
      final resources = <DarwinTraversalResource>[];

      try {
        final components = path_semantics.components(path);

        _require_capacity(resources, directory_budget, path);

        final anchor = components.isEmpty
            ? _establish_namespace_root(path, resources)
            : _establish_named_root(
                path,
                components,
                resources,
                directory_budget,
              );

        anchor.verify();

        return MacOsTraversalRoot(anchor: anchor, name_reader: _name_reader);
      } catch (error) {
        if (resources.isNotEmpty) {
          _verifier.release_resources(
            resources,
            path: path,
            execution_error: error,
          );
        }

        rethrow;
      }
    });
  }

  /// Establishes the filesystem namespace root.
  ///
  /// [path] must identify `/`.
  /// [resources] retains acquired resource ownership until
  /// successful transfer to the traversal root.
  MacOsTraversalAnchor _establish_namespace_root(
    TargetPath path,
    List<DarwinTraversalResource> resources,
  ) {
    final directory = _verifier.native.open_root();

    resources.add(directory);

    final observed = _verifier.metadata.inspect_descriptor(
      directory.descriptor,
      path: path.value,
    );

    _verifier.require_identity(
      observed,
      path,
      operation: TargetInspectionOperation.establishTraversalRoot,
    );

    return MacOsTraversalAnchor(
      requested_path: path,
      established_path: path,
      snapshot: observed,
      verifier: _verifier,
      directory: directory,
    );
  }

  /// Establishes a named directory or regular-file root.
  ///
  /// [components] contains the validated absolute path components.
  /// [resources] retains temporary and established resources.
  /// [directory_budget] bounds concurrent directory ownership.
  MacOsTraversalAnchor _establish_named_root(
    TargetPath path,
    List<String> components,
    List<DarwinTraversalResource> resources,
    int directory_budget,
  ) {
    final parent_path = _resolve_parent(components);

    final parent = _establish_parent(parent_path, resources, directory_budget);

    final parent_snapshot = _verifier.metadata.inspect_descriptor(
      parent.descriptor,
      path: parent_path.value,
    );

    final name = components.last;
    final established_path = path_semantics.child(parent_path, name);

    final observed = _verifier.metadata.inspect_relative(
      parent.descriptor,
      name,
      path: path.value,
    );

    _validate_root_kind(path, observed);

    DarwinTraversalResource? directory;

    if (observed.type == DarwinFileType.directory) {
      _require_capacity(resources, directory_budget, path);

      directory = _verifier.open_verified_directory(
        parent: parent,
        name: name,
        path: path,
        expected: observed,
      );

      resources.add(directory);
    }

    return MacOsTraversalAnchor(
      requested_path: path,
      established_path: established_path,
      snapshot: observed,
      verifier: _verifier,
      parent: parent,
      parent_snapshot: parent_snapshot,
      parent_path: parent_path,
      base_name: name,
      directory: directory,
    );
  }

  /// Resolves explicitly requested ancestor aliases.
  ///
  /// [components] contains the validated requested path.
  ///
  /// The final root component is deliberately excluded from
  /// symbolic-link resolution.
  TargetPath _resolve_parent(List<String> components) {
    final parent_components = components.take(components.length - 1);

    final requested_parent = '/${parent_components.join('/')}';

    return TargetPath(Directory(requested_parent).resolveSymbolicLinksSync());
  }

  /// Establishes the resolved native parent directory.
  ///
  /// Every component is opened individually without following
  /// symbolic links. Acquired identities are checked before
  /// the previous supporting descriptor is released.
  ///
  /// [resources] retains currently acquired directory resources.
  /// [directory_budget] bounds acquisition, including transient
  /// parent-to-child descriptor overlap.
  DarwinTraversalResource _establish_parent(
    TargetPath path,
    List<DarwinTraversalResource> resources,
    int directory_budget,
  ) {
    _require_capacity(resources, directory_budget, path);

    var current = _verifier.native.open_root();
    var location = TargetPath('/');

    resources.add(current);

    for (final component in path_semantics.components(path)) {
      location = path_semantics.child(location, component);

      _require_capacity(resources, directory_budget, location);

      final observed = _verifier.metadata.inspect_relative(
        current.descriptor,
        component,
        path: location.value,
      );

      final next = _verifier.open_verified_directory(
        parent: current,
        name: component,
        path: location,
        expected: observed,
      );

      resources.add(next);

      _verifier.release_resources([current], path: location);

      resources.remove(current);

      current = next;
    }

    return current;
  }

  /// Validates the established root's identity and entry kind.
  ///
  /// Only regular files and directories are valid standalone
  /// traversal roots.
  void _validate_root_kind(TargetPath path, DarwinStatSnapshot observed) {
    const operation = TargetInspectionOperation.establishTraversalRoot;

    _verifier.require_identity(observed, path, operation: operation);

    if (observed.type != DarwinFileType.directory &&
        observed.type != DarwinFileType.regular_file) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.unsupportedRootKind,
        operation: operation,
        path: path,
        message: 'Traversal requires a directory or regular-file root.',
      );
    }
  }

  /// Requires capacity for one additional directory resource.
  ///
  /// [resources] contains currently owned directory descriptors.
  /// [budget] defines the maximum permitted concurrent ownership.
  /// [path] identifies the attempted acquisition.
  void _require_capacity(
    List<DarwinTraversalResource> resources,
    int budget,
    TargetPath path,
  ) {
    if (budget < 1 || resources.length >= budget) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.resourceBudgetExceeded,
        operation: TargetInspectionOperation.establishTraversalRoot,
        path: path,
        message: 'Root establishment exceeded its directory budget.',
      );
    }
  }
}
