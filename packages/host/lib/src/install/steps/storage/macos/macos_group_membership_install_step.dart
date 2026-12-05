import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../../storage/macos/macos_authorized_group.dart';
import '../../../macos/macos_installation_context.dart';
import 'macos_authorized_group_install_step.dart';

/// Authorizes the intended installation user to access shared Rudra storage.
///
/// Requires the dedicated machine-wide authorization group.
///
/// Membership is retained during ordinary uninstallation.
/// Revoking data-access authorization is a separate administrator
/// operation.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/macos/macos_installation_context.dart';
/// import 'package:rudra_host/src/install/steps/storage/macos/macos_group_membership_install_step.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final directory_services = DarwinDirectoryServices(); // returns: DarwinDirectoryServices
///
///   final context = await MacOsInstallationContext.resolve(
///     username: 'alice',
///     directory_services: directory_services,
///   ); // returns: MacOsInstallationContext
///
///   final step = MacOsGroupMembershipInstallStep(
///     context: context,
///     directory_services: directory_services,
///   ); // returns: MacOsGroupMembershipInstallStep
/// }
/// ```
final class MacOsGroupMembershipInstallStep implements HostInstallStep {
  /// Creates an inactive membership installation contribution.
  ///
  /// [context] identifies the intended installation user.
  /// [directory_services] supplies native group and user operations.
  const MacOsGroupMembershipInstallStep({
    required MacOsInstallationContext context,
    required DarwinDirectoryServices directory_services,
  }) : _context = context,
       _directory_services = directory_services;

  /// Explicitly resolved intended installation user.
  final MacOsInstallationContext _context;

  /// Native Directory Services capability.
  final DarwinDirectoryServices _directory_services;

  /// Stable installation responsibility identifier.
  static const step_id = 'storage.group_membership';

  /// Stable installer registry key identifying the intended user’s membership
  /// in the Rudra authorized group.
  @override
  String get id => step_id;

  /// Step IDs that must be satisfied before this step can be applied.
  @override
  Set<String> get prerequisites => const {
    MacOsAuthorizedGroupInstallStep.step_id,
  };

  /// Reads native evidence for the intended user’s membership in the Rudra
  /// authorized group.
  ///
  /// [operation] selects the installation or removal interpretation of that
  /// evidence.
  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    if (operation == HostInstallOperation.uninstall) {
      return const HostInstallInspection(
        disposition: HostInstallDisposition.satisfied,
        description: 'Existing user authorization is retained.',
      );
    }

    try {
      await _context.validate(_directory_services);

      final group = await MacOsAuthorizedGroup.resolve(_directory_services);

      if (group == null) {
        // The complete installer preflight executes before
        // the prerequisite group installation step.
        return const HostInstallInspection(
          disposition: HostInstallDisposition.change_required,
          description: 'Authorization requires creation of the Rudra group.',
        );
      }

      final groups = await _directory_services.group_ids(_context.user.name);

      if (groups.contains(group.gid)) {
        return HostInstallInspection(
          disposition: HostInstallDisposition.satisfied,
          description: '${_context.user.name} is authorized.',
        );
      }

      return HostInstallInspection(
        disposition: HostInstallDisposition.change_required,
        description: '${_context.user.name} requires Rudra authorization.',
      );
    } on Exception catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  /// Applies the provisioned state for the intended user’s membership in the
  /// Rudra authorized group under the caller’s installation ownership.
  @override
  Future<void> install() async {
    await _context.validate(_directory_services);

    final group = await MacOsAuthorizedGroup.resolve(_directory_services);

    if (group == null) {
      throw const DarwinDirectoryServicesException(
        'The prerequisite Rudra group has not been established.',
      );
    }

    final groups = await _directory_services.group_ids(_context.user.name);

    if (groups.contains(group.gid)) {
      return;
    }

    await _directory_services.add_member(group: group, user: _context.user);
  }

  /// Applies the removal operation for the intended user’s membership in the
  /// Rudra authorized group under the caller’s installation ownership.
  @override
  Future<void> uninstall() async {
    // Ordinary uninstallation does not revoke authorization
    // to access retained machine-wide workflow persistence.
  }
}
