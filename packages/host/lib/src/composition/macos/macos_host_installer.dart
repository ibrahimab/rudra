import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../install/host_installation.dart';
import '../../install/macos/macos_host_removal.dart';
import '../../install/macos/macos_installation_context.dart';
import '../../install/macos/macos_removal_receipt.dart';
import '../../install/steps/executable/host_executable_bundle.dart';
import '../../install/steps/executable/macos/macos_executable_bundle_install_step.dart';
import '../../install/steps/executable/macos/macos_executable_bundle_provisioner.dart';
import '../../install/steps/runtime/macos/macos_user_runtime_install_step.dart';
import '../../install/steps/storage/macos/macos_authorized_group_install_step.dart';
import '../../install/steps/storage/macos/macos_group_membership_install_step.dart';
import '../../install/steps/storage/macos/macos_shared_storage_install_steps.dart';
import '../../install/steps/storage/macos/macos_shared_storage_provisioner.dart';
import '../../ownership/macos/macos_installation_lease.dart';
import '../../ownership/macos/macos_installation_ownership.dart';
import '../../plugins/service/macos/configuration/macos_launch_agent_directory_validation.dart';
import '../../plugins/service/macos/ownership/macos_service_operation_ownership.dart';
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
/// Run on macOS and replace the fixture path with a trusted compiled production
/// bundle for the selected account.
///
/// ```dart
/// import 'package:rudra_host/src/composition/macos/macos_host_installer.dart';
///
/// Future<void> main() async {
///   final installation = await compose_macos_host_installation(
///     username: 'alice',
///     bundle_directory: '/workspace/rudra/build/rudra-cli/bundle',
///   ); // returns: HostInstallation
///
///   final plan = await installation.plan(); // returns: HostInstallPlan
/// }
/// ```
Future<HostInstallation> compose_macos_host_installation({
  String? username,
  HostRemovalScope? removal_scope,
  String? bundle_directory,
  DarwinDirectoryServices? directory_services,
  MacOsStorageValidation validation = const MacOsStorageValidation(),
  MacOsInstallationOwnership ownership = const MacOsInstallationOwnership(),
  int administrator_gid = 0,
  bool allow_missing_bundle_source = false,
  Future<void> Function()? retire_login,
  Future<MacOsLoginStatus> Function(MacOsLoginOperation, DarwinUserIdentity)
      login =
      inspect_macos_login_for_removal,
  Future<String?> Function(DarwinUserIdentity) legacy_agent =
      find_legacy_launch_agent,
  MacOsServiceOperationOwnership? Function(DarwinUserIdentity)?
  service_ownership,
  Future<void> Function(String) verify_signature = require_macos_app_signature,
}) async {
  final services = directory_services ?? DarwinDirectoryServices();

  final scope = removal_scope ?? HostRemovalScope.user;
  final machine = scope != HostRemovalScope.user;
  if (machine
      ? username != null || bundle_directory != null
      : username == null) {
    throw ArgumentError(
      'The selected installation scope has incompatible inputs.',
    );
  }
  final context = username == null
      ? null
      : await MacOsInstallationContext.resolve(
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
  final receipt = MacOsRemovalReceipt(
    '${executable_bundle.bundle_directory}${MacOsResourceLayout.removal_receipt_suffix}',
    validation,
  );
  final removal = MacOsHostRemoval(
    scope: scope,
    context: context,
    services: services,
    validation: validation,
    storage: storage,
    bundle: executable_bundle,
    receipt: receipt,
    login: retire_login == null ? login : null,
    legacy_agent: retire_login == null ? legacy_agent : (_) async => null,
    service_ownership:
        service_ownership ??
        (user) => retire_login == null
            ? MacOsServiceOperationOwnership(
                validation: MacOsLaunchAgentDirectoryValidation(
                  user: user,
                  allow_administrator: true,
                ),
              )
            : null,
  );
  final installer = HostInstaller(
    steps: [
      if (context != null) ...[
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
          before_publish: () async {
            if (MacOsStorageValidation.inspect_entry(
                  executable_bundle.retired_bundle_directory,
                ) !=
                null) {
              throw FileSystemException(
                'Finish the pending Rudra removal first.',
                executable_bundle.retired_bundle_directory,
              );
            }
            await receipt.remove();
          },
        ),
      ],
    ],
    removal_steps: removal.contributions,
  );

  return HostInstallation(
    installer: installer,
    inspect_coordination: ownership.is_provisioned,
    acquire_mutation_ownership: ownership.acquire_installer,
    inspect_removal_ownership: ownership.inspect_removal_ownership,
    retire_login: retire_login,
    removal_scope: scope,
    coordination_path: ownership.lock_path,
    retire_coordination: machine
        ? (lease) => ownership.retire(lease as MacOsInstallationLease)
        : null,
  );
}
