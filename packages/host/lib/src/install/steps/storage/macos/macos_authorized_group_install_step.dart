import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../storage/macos/macos_authorized_group.dart';

/// Establishes the dedicated machine-wide Rudra authorization group.
///
/// Existing recognized groups are reused. Conflicting or
/// unrecognized groups block installation.
///
/// The group is retained during uninstallation because it may
/// authorize other users and protect retained workflow persistence.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_authorized_group_install_step.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final step = MacOsAuthorizedGroupInstallStep(
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsAuthorizedGroupInstallStep
///
///   final inspection = await step.inspect(HostInstallOperation.install);
///   // returns: HostInstallInspection
/// }
/// ```
final class MacOsAuthorizedGroupInstallStep implements HostInstallStep {
  /// Creates an inactive group installation contribution.
  ///
  /// [directory_services] supplies native group inspection and
  /// administrator-authorized creation.
  const MacOsAuthorizedGroupInstallStep({
    required DarwinDirectoryServices directory_services,
  }) : _directory_services = directory_services;

  /// Native Directory Services capability.
  final DarwinDirectoryServices _directory_services;

  /// Stable installation responsibility identifier.
  static const step_id = 'storage.authorized_group';

  /// Stable installer registry key identifying the machine-wide Rudra
  /// authorized group.
  @override
  String get id => step_id;

  /// Step IDs that must be satisfied before this step can be applied.
  @override
  Set<String> get prerequisites => const {};

  /// Reads native evidence for the machine-wide Rudra authorized group.
  ///
  /// [operation] selects the installation or removal interpretation of that
  /// evidence.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    if (operation == HostInstallOperation.uninstall) {
      return const HostInstallInspection(
        disposition: HostInstallDisposition.satisfied,
        description: 'The shared Rudra authorization group is retained.',
      );
    }

    try {
      final group = await MacOsAuthorizedGroup.resolve(_directory_services);

      if (group == null) {
        return const HostInstallInspection(
          disposition: HostInstallDisposition.change_required,
          description: 'The dedicated Rudra group must be created.',
        );
      }

      return HostInstallInspection(
        disposition: HostInstallDisposition.satisfied,
        description: 'The Rudra group is established with GID ${group.gid}.',
      );
    } on Exception catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  /// Applies the provisioned state for the machine-wide Rudra authorized group
  /// under the caller’s installation ownership.
  @override
  Future<void> install() async {
    final group = await MacOsAuthorizedGroup.resolve(_directory_services);

    if (group != null) {
      return;
    }

    await _directory_services.create_group(
      name: MacOsAuthorizedGroup.name,
      real_name: MacOsAuthorizedGroup.real_name,
    );
  }

  /// Applies the removal operation for the machine-wide Rudra authorized group
  /// under the caller’s installation ownership.
  @override
  Future<void> uninstall() async {
    // The group protects shared resources and may authorize
    // users other than the one whose installation is removed.
  }
}
