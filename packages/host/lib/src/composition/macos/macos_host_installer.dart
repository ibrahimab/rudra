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
import '../../plugins/service/macos/login/macos_login_integration.dart';
import '../../storage/macos/macos_authorized_group.dart';
import '../../storage/macos/macos_storage_validation.dart';

/// Composes the macOS host installation application.
///
/// [username] identifies the explicitly intended operating-system user.
/// [bundle_directory] optionally supplies existing production artifacts.
///
/// [directory_services], [validation], [ownership] and [administrator_gid]
/// optionally supply trusted isolated native composition. [verify_signature]
/// and [retire_login] can substitute native operations in disposable fixtures.
/// [allow_missing_bundle_source] supports startup planning before consent.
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
  bool allow_missing_bundle_source = false,
  Future<void> Function()? retire_login,
  Future<void> Function(String) verify_signature = require_macos_app_signature,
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

  final executable_bundle = MacOsExecutableBundleProvisioner(
    validation: validation,
    administrator_gid: administrator_gid,
    verify_signature: verify_signature,
  );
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
        provisioner: executable_bundle,
        allow_missing_source: allow_missing_bundle_source,
      ),
    ],
  );

  return HostInstallation(
    installer: installer,
    inspect_coordination: ownership.is_provisioned,
    acquire_mutation_ownership: ownership.acquire_installer,
    retire_login:
        retire_login ??
        () async {
          final legacy = await find_legacy_launch_agent(context.user);
          if (legacy != null) {
            throw StateError(
              'Cannot safely retire the legacy Rudra login definition at $legacy.',
            );
          }
          try {
            await executable_bundle.is_satisfied(null);
          } on FileSystemException catch (error) {
            throw FileSystemException(
              'Cannot confirm login removal through the installed Rudra application. ${error.message}',
              error.path,
              error.osError,
            );
          }
          await invoke_macos_login_operation(
            MacOsLoginOperation.unregister,
            user: context.user,
          );
        },
  );
}
