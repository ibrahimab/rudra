import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import '../mac_os_inspection_mapper.dart';
import 'darwin_traversal_resource.dart';
import 'mac_os_traversal_verifier.dart';

/// Retains native evidence establishing a filesystem traversal root.
///
/// The anchor borrows resources from the owning traversal root.
/// It does not independently dispose those resources.
///
/// Root paths and descriptor relationships are revalidated
/// during traversal.
///
/// Supply an established scope anchor from native traversal for the current
/// root.
///
/// ```dart
/// import 'package:rudra_target_inspection/src/macos/traversal/mac_os_traversal_anchor.dart';
///
/// void use_anchor(MacOsTraversalAnchor anchor) {
///   anchor.verify();
///   print(anchor.requested_path.value); // prints: the requested target-native path
///   print(anchor.established_path.value); // prints: the established native path
/// }
/// ```
final class MacOsTraversalAnchor {
  /// Creates root verification evidence.
  ///
  /// [requested_path] retains the original requested spelling.
  /// [established_path] retains the resolved ancestor location.
  /// [snapshot] contains the established root identity.
  /// [verifier] supplies native identity verification.
  ///
  /// [parent], [parent_snapshot], [parent_path] and [base_name]
  /// describe the immediate established parent relationship.
  /// They are absent for the filesystem namespace root.
  ///
  /// [directory] is present when the established base is a directory.
  MacOsTraversalAnchor({
    required this.requested_path,
    required this.established_path,
    required this.snapshot,
    required this.verifier,
    this.parent,
    this.parent_snapshot,
    this.parent_path,
    this.base_name,
    this.directory,
  }) {
    _validate_configuration();
  }

  /// Original requested root spelling.
  final TargetPath requested_path;

  /// Native root location after ancestor resolution.
  final TargetPath established_path;

  /// Established root metadata and identity.
  final DarwinStatSnapshot snapshot;

  /// Native identity verification capability.
  final MacOsTraversalVerifier verifier;

  /// Borrowed established parent directory resource.
  final DarwinTraversalResource? parent;

  /// Verified metadata of the established parent.
  final DarwinStatSnapshot? parent_snapshot;

  /// Established native parent location.
  final TargetPath? parent_path;

  /// Immediate root name within the established parent.
  final String? base_name;

  /// Borrowed root directory resource, when applicable.
  final DarwinTraversalResource? directory;

  /// Revalidates the established filesystem root.
  ///
  /// Verifies the requested and established path identities,
  /// the supporting parent descriptor and the current root
  /// descriptor when applicable.
  ///
  /// Throws a typed inspection exception on uncertainty.
  void verify() {
    const operation = TargetInspectionOperation.verifyTraversal;

    MacOsInspectionMapper.perform<void>(requested_path, operation, () {
      _verify_requested_location();
      _verify_parent_relationship();
      _verify_root_descriptor();
    });
  }

  /// Validates consistency of supplied root evidence.
  ///
  /// Supporting parent evidence must be supplied as a complete
  /// set rather than partially available native state.
  void _validate_configuration() {
    final has_parent = parent != null;

    if ((parent_snapshot != null) != has_parent ||
        (parent_path != null) != has_parent ||
        (base_name != null) != has_parent) {
      throw ArgumentError('Incomplete native root parent evidence.');
    }

    if ((snapshot.type == DarwinFileType.directory) != (directory != null)) {
      throw ArgumentError('Inconsistent native root directory evidence.');
    }
  }

  /// Verifies both requested and established root locations.
  ///
  /// Final symbolic-link components remain unfollowed.
  ///
  /// These pathname checks verify the root anchor only.
  /// Descendant inspection remains descriptor-relative.
  void _verify_requested_location() {
    final requested = verifier.metadata.inspect(requested_path.value);

    verifier.require_same_entry(snapshot, requested, requested_path);

    if (requested_path.value != established_path.value) {
      final established = verifier.metadata.inspect(established_path.value);

      verifier.require_same_entry(snapshot, established, requested_path);
    }
  }

  /// Verifies the retained native parent and root relationship.
  void _verify_parent_relationship() {
    final resource = parent;

    if (resource == null) {
      return;
    }

    final expected_parent = parent_snapshot!;
    final location = parent_path!;

    final opened_parent = verifier.metadata.inspect_descriptor(
      resource.descriptor,
      path: location.value,
    );

    final linked_parent = verifier.metadata.inspect(location.value);

    verifier.require_same_entry(expected_parent, opened_parent, location);

    verifier.require_same_entry(expected_parent, linked_parent, location);

    final linked_root = verifier.metadata.inspect_relative(
      resource.descriptor,
      base_name!,
      path: requested_path.value,
    );

    verifier.require_same_entry(snapshot, linked_root, requested_path);
  }

  /// Verifies the actual opened root directory, when applicable.
  void _verify_root_descriptor() {
    final resource = directory;

    if (resource == null) {
      return;
    }

    final opened = verifier.metadata.inspect_descriptor(
      resource.descriptor,
      path: requested_path.value,
    );

    verifier.require_same_entry(snapshot, opened, requested_path);
  }
}
