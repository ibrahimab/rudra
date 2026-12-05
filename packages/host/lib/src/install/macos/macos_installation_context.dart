import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Identifies the intended operating-system user of an installation.
///
/// The intended user is independent of the effective administrator
/// performing installation.
///
/// Construction does not authorize the user or modify native resources.
///
/// Example:
/// ```dart
/// import 'package:rudra_host/src/install/macos/macos_installation_context.dart';
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final context = await MacOsInstallationContext.resolve(
///     username: 'alice',
///     directory_services: DarwinDirectoryServices(),
///   ); // returns: MacOsInstallationContext
///
///   print(context.user.uid); // prints: the selected account’s numeric UID
/// }
/// ```
final class MacOsInstallationContext {
  /// Creates a context for an already resolved native [user].
  ///
  /// Throws [ArgumentError] when the user represents root or
  /// an invalid native user identifier.
  MacOsInstallationContext({required this.user}) {
    if (user.uid <= 0 || user.primary_gid < 0) {
      throw ArgumentError.value(
        user,
        'user',
        'Expected a valid non-root installation user.',
      );
    }
  }

  /// Intended user for authorization and runtime provisioning.
  final DarwinUserIdentity user;

  /// Resolves the explicitly supplied installation [username].
  ///
  /// [directory_services] supplies native account resolution.
  ///
  /// Returns an installation context without modifying native
  /// resources or granting group membership.
  ///
  /// Native identity resolution failures propagate.
  static Future<MacOsInstallationContext> resolve({
    required String username,
    required DarwinDirectoryServices directory_services,
  }) async {
    final user = await directory_services.resolve_user(username);

    return MacOsInstallationContext(user: user);
  }

  /// Revalidates the intended user's identity.
  ///
  /// [directory_services] supplies the current native observation.
  ///
  /// Returns normally when the account still matches the
  /// installation context.
  ///
  /// Throws [DarwinDirectoryServicesException] when the account
  /// cannot be resolved or its identity has changed.
  Future<void> validate(DarwinDirectoryServices directory_services) async {
    final current = await directory_services.resolve_user(user.name);

    if (current != user) {
      throw const DarwinDirectoryServicesException(
        'The intended installation user identity changed.',
      );
    }
  }
}
