import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../mac_os_inspection_mapper.dart';
import 'darwin_traversal_io.dart';
import 'darwin_traversal_resource.dart';

/// Verifies native filesystem identity and directory acquisition.
///
/// Verification compares observed directory entries with the
/// actual objects referenced by acquired descriptors.
///
/// Does not claim atomic containment during concurrent
/// namespace modification.
///
/// Supply the established parent anchor and a fresh descriptor-relative
/// metadata snapshot on macOS.
///
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_inspection/src/macos/traversal/darwin_traversal_resource.dart';
/// import 'package:rudra_target_inspection/src/macos/traversal/mac_os_traversal_verifier.dart';
///
/// void verify_observation(
///   DarwinTraversalResource parent,
///   DarwinStatSnapshot snapshot,
/// ) {
///   final verifier = MacOsTraversalVerifier(); // returns: MacOsTraversalVerifier
///
///   final directory = verifier.open_verified_directory(
///     parent: parent,
///     name: 'projects',
///     path: TargetPath('/workspace/projects'),
///     expected: snapshot,
///   ); // returns: DarwinTraversalResource
///
///   directory.close();
/// }
/// ```
final class MacOsTraversalVerifier {
  /// Creates native filesystem traversal verification.
  ///
  /// [metadata] optionally substitutes the native metadata bridge.
  /// [native] optionally substitutes native directory acquisition.
  ///
  /// Intrinsic dependencies are constructed when omitted.
  /// Construction does not acquire filesystem resources.
  MacOsTraversalVerifier({DarwinLStat? metadata, DarwinTraversalIo? native})
    : metadata = metadata ?? DarwinLStat(),
      native = native ?? DarwinTraversalIo();

  /// Native metadata inspection capability.
  final DarwinLStat metadata;

  /// Native directory acquisition capability.
  final DarwinTraversalIo native;

  /// Requires available native identity for [snapshot].
  ///
  /// [path] identifies the affected filesystem location.
  /// [operation] identifies the attempted verification.
  ///
  /// Throws a typed inspection exception when identity is unknown.
  void require_identity(
    DarwinStatSnapshot snapshot,
    TargetPath path, {
    TargetInspectionOperation operation =
        TargetInspectionOperation.verifyTraversal,
  }) {
    if (snapshot.inode <= 0) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.identityUnavailable,
        operation: operation,
        path: path,
        message: 'Required native filesystem identity is unavailable.',
      );
    }
  }

  /// Verifies that [actual] identifies the same object as [expected].
  ///
  /// [path] identifies the affected filesystem location.
  /// [operation] identifies the attempted verification.
  ///
  /// Unknown identity, changed identity and changed entry kind
  /// are rejected.
  void require_same_entry(
    DarwinStatSnapshot expected,
    DarwinStatSnapshot actual,
    TargetPath path, {
    TargetInspectionOperation operation =
        TargetInspectionOperation.verifyTraversal,
  }) {
    require_identity(expected, path, operation: operation);
    require_identity(actual, path, operation: operation);

    if (!expected.is_same_entry(actual) || expected.type != actual.type) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.identityChanged,
        operation: operation,
        path: path,
        message: 'Previously observed filesystem identity changed.',
      );
    }
  }

  /// Opens and verifies one immediate child directory.
  ///
  /// [parent] supplies the established directory descriptor.
  /// [name] identifies one immediate child.
  /// [path] supplies diagnostic context.
  /// [expected] contains the previously inspected native identity.
  ///
  /// Returns an independently owned directory resource.
  ///
  /// Failed verification releases the newly opened resource
  /// before propagating the failure.
  DarwinTraversalResource open_verified_directory({
    required DarwinTraversalResource parent,
    required String name,
    required TargetPath path,
    required DarwinStatSnapshot expected,
  }) {
    const operation = TargetInspectionOperation.openTraversalDirectory;

    require_identity(expected, path, operation: operation);

    if (expected.type != DarwinFileType.directory) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.notDirectory,
        operation: operation,
        path: path,
        message: 'The selected entry is not a directory.',
      );
    }

    return MacOsInspectionMapper.perform(path, operation, () {
      final resource = native.open_child(parent, name, path: path.value);

      try {
        _verify_acquisition(
          parent: parent,
          resource: resource,
          name: name,
          path: path,
          expected: expected,
        );

        return resource;
      } catch (error) {
        release_resources([resource], path: path, execution_error: error);

        rethrow;
      }
    });
  }

  /// Verifies the relationship between [parent] and [resource].
  ///
  /// [name] identifies the expected immediate directory entry.
  /// [expected] supplies its established native identity.
  /// [path] supplies diagnostic context.
  ///
  /// Both the opened descriptor and current parent directory
  /// entry must identify the established directory.
  void verify_directory_edge({
    required DarwinTraversalResource parent,
    required DarwinTraversalResource resource,
    required String name,
    required TargetPath path,
    required DarwinStatSnapshot expected,
  }) {
    const operation = TargetInspectionOperation.verifyTraversal;

    MacOsInspectionMapper.perform<void>(path, operation, () {
      final opened = metadata.inspect_descriptor(
        resource.descriptor,
        path: path.value,
      );

      final linked = metadata.inspect_relative(
        parent.descriptor,
        name,
        path: path.value,
      );

      require_same_entry(expected, opened, path);
      require_same_entry(expected, linked, path);
    });
  }

  /// Releases every supplied native resource.
  ///
  /// [resources] must be supplied in acquisition order.
  /// Release proceeds in reverse dependency order.
  ///
  /// [path] supplies diagnostic context.
  /// [execution_error] optionally preserves a preceding failure.
  ///
  /// All release attempts are performed even when one fails.
  /// Unconfirmed release produces a typed disposal failure.
  void release_resources(
    Iterable<DarwinTraversalResource> resources, {
    required TargetPath path,
    Object? execution_error,
  }) {
    final failures = <Object>[];

    for (final resource in resources.toList().reversed) {
      try {
        resource.close();
      } catch (error) {
        failures.add(error);
      }
    }

    if (failures.isNotEmpty) {
      throw TargetInspectionException(
        code: TargetInspectionErrorCode.resourceDisposalFailed,
        operation: TargetInspectionOperation.disposeTraversalResource,
        path: path,
        message: 'Native traversal resource release could not be confirmed.',
        cause: (
          failures: List<Object>.unmodifiable(failures),
          execution_error: execution_error,
        ),
      );
    }
  }

  /// Verifies a newly opened directory against its original observation.
  ///
  /// Descriptor inspection prevents a replaced directory from
  /// inheriting the identity of the originally inspected entry.
  ///
  /// Rechecking the parent entry detects observed namespace
  /// substitution during acquisition.
  void _verify_acquisition({
    required DarwinTraversalResource parent,
    required DarwinTraversalResource resource,
    required String name,
    required TargetPath path,
    required DarwinStatSnapshot expected,
  }) {
    const operation = TargetInspectionOperation.openTraversalDirectory;

    final opened = metadata.inspect_descriptor(
      resource.descriptor,
      path: path.value,
    );

    require_same_entry(expected, opened, path, operation: operation);

    final linked = metadata.inspect_relative(
      parent.descriptor,
      name,
      path: path.value,
    );

    require_same_entry(expected, linked, path, operation: operation);
  }
}
