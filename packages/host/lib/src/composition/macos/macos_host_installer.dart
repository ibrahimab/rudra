import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../install/host_installation.dart';
import '../../install/macos/macos_installation_context.dart';
import '../../install/steps/executable/host_executable_bundle.dart';
import '../../install/steps/executable/macos/macos_executable_bundle_install_step.dart';
import '../../install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import '../../install/steps/runtime/macos/macos_user_runtime_install_step.dart';
import '../../install/steps/storage/macos/macos_authorized_group_install_step.dart';
import '../../install/steps/storage/macos/macos_group_membership_install_step.dart';
import '../../install/steps/storage/macos/macos_shared_storage_install_steps.dart';
import '../../install/steps/storage/macos/macos_shared_storage_provisioner.dart';
import '../../ownership/macos/macos_installation_ownership.dart';
import '../../storage/macos/macos_authorized_group.dart';
import '../../storage/macos/macos_storage_validation.dart';

/// Composes the macOS host installation application.
///
/// [username] identifies the explicitly intended operating-system user.
/// [bundle_directory] optionally supplies existing production artifacts.
///
/// [directory_services], [validation], [ownership] and [administrator_gid]
/// optionally supply trusted isolated native composition.
///
/// Returns the portable installer assembled with native contributions
/// and machine-wide ownership coordination.
///
/// Resolves the intended native identity without creating or changing
/// installation resources.
///
/// Native account resolution and contribution registration failures propagate.
///
/// Example:
/// ```dart
/// final installation = await compose_macos_host_installation(
///   username: 'alice',
///   bundle_directory: '/workspace/rudra/build/rudra-cli/bundle',
/// );
///
/// final plan = await installation.plan();
/// ```
Future<HostInstallation> compose_macos_host_installation({
  required String username,
  String? bundle_directory,
  DarwinDirectoryServices? directory_services,
  MacOsStorageValidation validation = const MacOsStorageValidation(),
  MacOsInstallationOwnership ownership = const MacOsInstallationOwnership(),
  int administrator_gid = 0,
}) async {
  final services = directory_services ?? DarwinDirectoryServices();

  final context = await MacOsInstallationContext.resolve(
    username: username,
    directory_services: services,
  );

  final storage = MacOsSharedStorageProvisioner(
    validation: validation,
    resolve_group_id: () async {
      final group = await MacOsAuthorizedGroup.resolve(services);

      return group?.gid;
    },
  );

  final bundle = bundle_directory == null
      ? null
      : HostExecutableBundle(directory: Directory(bundle_directory));

  final installer = HostInstaller(
    steps: [
      MacOsAuthorizedGroupInstallStep(directory_services: services),
      MacOsGroupMembershipInstallStep(
        context: context,
        directory_services: services,
      ),
      MacOsSharedDirectoryInstallStep(provisioner: storage),
      MacOsSharedDatabaseInstallStep(provisioner: storage),
      MacOsRuntimeParentInstallStep(provisioner: storage),
      MacOsUserRuntimeInstallStep(
        context: context,
        directory_services: services,
        validation: validation,
      ),
      MacOsExecutableBundleInstallStep(
        source: bundle,
        provisioner: MacOsExecutableBundleProvisioner(
          validation: validation,
          administrator_gid: administrator_gid,
        ),
      ),
    ],
  );

  return HostInstallation(
    installer: installer,
    inspect_coordination: ownership.is_provisioned,
    acquire_mutation_ownership: ownership.acquire_installer,
  );
}
