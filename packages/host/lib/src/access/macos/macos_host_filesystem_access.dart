import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Locates the current macOS user's home for installed host access setup.
///
/// Returns null when the host bundle is absent or the caller is root.
/// Resolves the home through the native account directory. Identity lookup
/// failures propagate. This does not inspect or grant any privacy permissions.
///
/// Example:
/// ```dart
/// final home = await macos_host_access_home(); // returns: String?
/// assert(home == null || home.startsWith('/'));
/// ```
Future<String?> macos_host_access_home() async {
  if (!Platform.isMacOS || macos_effective_uid() == 0) return null;
  final bundle_kind = await FileSystemEntity.type(
    MacOsResourceLayout.bundle_directory,
    followLinks: false,
  );
  if (bundle_kind != FileSystemEntityType.directory ||
      !await File(MacOsResourceLayout.executable_path).exists()) {
    return null;
  }

  final identity = await Process.run('/usr/bin/id', ['-un']);
  if (identity.exitCode != 0) {
    throw StateError('Unable to resolve the current macOS account.');
  }
  final user = await DarwinDirectoryServices().resolve_user(
    identity.stdout.toString().trim(),
  );
  if (user.uid != macos_effective_uid()) {
    throw StateError('The current macOS account identity changed.');
  }
  return DarwinHomeDirectory().resolve(user);
}

/// Opens the Full Disk Access pane for an explicitly requested privacy setup.
///
/// [run] optionally substitutes the native process calls. Returns whether
/// macOS accepted the pane URL, independently of any setting the user later
/// changes. Native process exceptions propagate. Root and non-macOS callers
/// return false.
///
/// Example:
/// ```dart
/// // After the user explicitly chooses to open Full Disk Access on macOS:
/// final opened = await open_macos_host_access_settings(); // returns: bool
/// ```
Future<bool> open_macos_host_access_settings({DarwinProcessRunner? run}) async {
  if (!Platform.isMacOS || macos_effective_uid() == 0) return false;

  final execute = run ?? Process.run;
  final version = await execute('/usr/bin/sw_vers', ['-productVersion']);
  final major = version.exitCode == 0
      ? int.tryParse(version.stdout.toString().trim().split('.').first)
      : null;

  // Apple's EndpointSecurity/ESClient.h documents separate URLs for System
  // Settings and its predecessor. Use the current URL if the version is unknown.
  final pane = major != null && major < 13
      ? 'com.apple.preference.security'
      : 'com.apple.settings.PrivacySecurity.extension';
  final result = await execute('/usr/bin/open', [
    'x-apple.systempreferences:$pane?Privacy_AllFiles',
  ]);
  return result.exitCode == 0;
}
