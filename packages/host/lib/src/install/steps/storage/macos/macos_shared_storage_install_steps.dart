import 'package:rudra_sdk/rudra_sdk.dart';

import 'macos_authorized_group_install_step.dart';
import 'macos_shared_storage_provisioner.dart';

/// Shared implementation of native storage installation contributions.
///
/// Each contribution retains an independently registered resource identity
/// while delegating native inspection and mutation to its provisioner.
abstract base class _MacOsSharedStorageInstallStep implements HostInstallStep {
  /// Creates an inactive contribution for [resource].
  ///
  /// [provisioner] owns native resource inspection and mutation.
  const _MacOsSharedStorageInstallStep({
    required MacOsSharedStorageProvisioner provisioner,
    required MacOsSharedStorageResource resource,
  }) : _provisioner = provisioner,
       _resource = resource;

  /// Native shared storage provisioning capability.
  final MacOsSharedStorageProvisioner _provisioner;

  /// Independently managed storage resource.
  final MacOsSharedStorageResource _resource;

  /// Inspects the resource for the requested [operation].
  ///
  /// Returns satisfied, change-required or blocked evidence.
  /// Ordinary uninstallation retains all shared storage resources.
  ///
  /// Performs no native mutation.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    if (operation == HostInstallOperation.uninstall) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.satisfied,
        description: 'Shared resource $id is retained.',
      );
    }

    try {
      final satisfied = await _provisioner.is_satisfied(_resource);

      return HostInstallInspection(
        disposition: satisfied
            ? HostInstallDisposition.satisfied
            : HostInstallDisposition.change_required,
        description: satisfied
            ? 'Shared resource $id is established.'
            : 'Shared resource $id must be established.',
      );
    } on Exception catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  /// Establishes the registered shared resource.
  ///
  /// Native prerequisites and resource state are revalidated by
  /// the provisioner. Native operation failures propagate.
  @override
  Future<void> install() {
    return _provisioner.install(_resource);
  }

  /// Retains the shared resource during ordinary uninstallation.
  ///
  /// Does not remove directories, databases or auxiliary files.
  @override
  Future<void> uninstall() async {
    // Shared resources may remain necessary for other authorized
    // users and retained workflow persistence.
  }
}

/// Establishes the machine-wide Rudra storage directory.
///
/// Requires the dedicated authorization group.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_install_steps.dart';
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_provisioner.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final provisioner = MacOsSharedStorageProvisioner.production(
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsSharedStorageProvisioner
///
///   final step = MacOsSharedDirectoryInstallStep(provisioner: provisioner);
///   // returns: MacOsSharedDirectoryInstallStep
/// }
/// ```
final class MacOsSharedDirectoryInstallStep
    extends _MacOsSharedStorageInstallStep {
  /// Creates an inactive shared directory contribution.
  ///
  /// [provisioner] supplies native storage operations.
  const MacOsSharedDirectoryInstallStep({
    required MacOsSharedStorageProvisioner provisioner,
  }) : super(
         provisioner: provisioner,
         resource: MacOsSharedStorageResource.data_directory,
       );

  /// Stable installation responsibility identifier.
  static const step_id = 'storage.shared_directory';

  /// Returns the registered installation responsibility.
  @override
  String get id => step_id;

  /// Requires establishment of the dedicated authorization group.
  @override
  Set<String> get prerequisites => const {
    MacOsAuthorizedGroupInstallStep.step_id,
  };
}

/// Establishes the shared WAL-mode SQLite database.
///
/// Requires the machine-wide storage directory.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_install_steps.dart';
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_provisioner.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final provisioner = MacOsSharedStorageProvisioner.production(
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsSharedStorageProvisioner
///
///   final step = MacOsSharedDatabaseInstallStep(provisioner: provisioner);
///   // returns: MacOsSharedDatabaseInstallStep
/// }
/// ```
final class MacOsSharedDatabaseInstallStep
    extends _MacOsSharedStorageInstallStep {
  /// Creates an inactive database installation contribution.
  ///
  /// [provisioner] supplies native storage and SQLite provisioning.
  const MacOsSharedDatabaseInstallStep({
    required MacOsSharedStorageProvisioner provisioner,
  }) : super(
         provisioner: provisioner,
         resource: MacOsSharedStorageResource.database,
       );

  /// Stable installation responsibility identifier.
  static const step_id = 'storage.shared_database';

  /// Returns the registered installation responsibility.
  @override
  String get id => step_id;

  /// Requires establishment of the shared storage directory.
  @override
  Set<String> get prerequisites => const {
    MacOsSharedDirectoryInstallStep.step_id,
  };
}

/// Establishes the protected parent of private user runtime directories.
///
/// Requires the machine-wide storage directory.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_install_steps.dart';
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_shared_storage_provisioner.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final provisioner = MacOsSharedStorageProvisioner.production(
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsSharedStorageProvisioner
///
///   final step = MacOsRuntimeParentInstallStep(provisioner: provisioner);
///   // returns: MacOsRuntimeParentInstallStep
/// }
/// ```
final class MacOsRuntimeParentInstallStep
    extends _MacOsSharedStorageInstallStep {
  /// Creates an inactive runtime parent contribution.
  ///
  /// [provisioner] supplies native directory provisioning.
  const MacOsRuntimeParentInstallStep({
    required MacOsSharedStorageProvisioner provisioner,
  }) : super(
         provisioner: provisioner,
         resource: MacOsSharedStorageResource.runtime_parent,
       );

  /// Stable installation responsibility identifier.
  static const step_id = 'storage.runtime_parent';

  /// Returns the registered installation responsibility.
  @override
  String get id => step_id;

  /// Requires establishment of the shared storage directory.
  @override
  Set<String> get prerequisites => const {
    MacOsSharedDirectoryInstallStep.step_id,
  };
}
