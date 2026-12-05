import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Defines the dedicated macOS group authorized to access Rudra storage.
///
/// The same definition is consumed by native provisioning and, once
/// integrated, production storage validation.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/storage/macos/macos_authorized_group.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final group = await MacOsAuthorizedGroup.resolve(DarwinDirectoryServices());
///
///   if (group != null) {
///     print(group.gid); // prints: the resolved authorized group’s numeric GID
///   }
/// }
/// ```
abstract final class MacOsAuthorizedGroup {
  /// Dedicated local Directory Services group name.
  static const name = 'rudra';

  /// Administrative marker identifying the dedicated Rudra group.
  ///
  /// This marker distinguishes expected provisioning from an
  /// unrelated group with the same short name. It is not a
  /// cryptographic ownership proof.
  static const real_name = 'Rudra Authorized Users';

  /// Resolves and validates the dedicated Rudra group.
  ///
  /// [directory_services] supplies trusted native group inspection.
  ///
  /// Returns null when the group has not been established.
  ///
  /// Throws [DarwinDirectoryServicesException] when an existing
  /// group does not satisfy Rudra's authorization requirements.
  static Future<DarwinGroupIdentity?> resolve(
    DarwinDirectoryServices directory_services,
  ) async {
    final group = await directory_services.resolve_group(name);

    if (group == null) {
      return null;
    }

    if (group.name != name || group.real_name != real_name || group.gid <= 0) {
      throw const DarwinDirectoryServicesException(
        'The existing Rudra group is not a recognized '
        'authorized storage group.',
      );
    }

    return group;
  }
}
