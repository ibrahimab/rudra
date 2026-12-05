/// Defines the macOS runtime locations shared by host and communication.
///
/// Example:
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final runtime = MacOsResourceLayout.user_runtime(macos_effective_uid());
///   // returns: the private runtime path for the effective UID
///   print(runtime); // prints: the private runtime path for the effective UID
/// }
/// ```
abstract final class MacOsResourceLayout {
  /// Administrator-controlled macOS application support location.
  static const application_support_directory = '/Library/Application Support';

  /// Machine-wide data directory, provisioned by an administrator.
  static const data_directory = '$application_support_directory/Rudra';

  /// Name of the administrator-controlled executable bundle directory.
  static const bundle_name = 'Rudra.app';

  /// Label of the former per-user, standalone LaunchAgent.
  static const legacy_agent_label = 'nl.ingeniousdev.rudra.host';

  /// Identity of the GUI-less application bundle.
  static const bundle_id = 'nl.ingeniousdev.rudra';

  /// Label of Rudra's bundled login agent.
  static const login_agent_label = '$bundle_id.host.login';

  /// Service Management looks up this name in Contents/Library/LaunchAgents.
  static const login_agent_name = '$login_agent_label.plist';

  /// Location of the signed login definition relative to the application.
  static const login_agent_path =
      'Contents/Library/LaunchAgents/$login_agent_name';

  /// Directory containing the Dart build's native libraries beside MacOS.
  static const library_relative_path = 'Contents/lib';

  /// The app's Service Management and executable identity.
  static const info_plist =
      '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$bundle_id</string>
  <key>CFBundleName</key><string>Rudra</string>
  <key>CFBundleExecutable</key><string>rudra</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSBackgroundOnly</key><true/>
</dict>
</plist>
''';

  /// Login runs the same managed host as a detached explicit start.
  static const login_agent_plist =
      '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$login_agent_label</string>
  <key>BundleProgram</key><string>$executable_relative_path</string>
  <key>ProgramArguments</key>
  <array><string>rudra</string><string>_host-run</string></array>
  <key>RunAtLoad</key><true/>
  <key>Umask</key><integer>7</integer>
</dict>
</plist>
''';

  /// Machine-wide executable bundle location.
  ///
  /// Kept separate from group-writable application persistence.
  static const bundle_directory = '$application_support_directory/$bundle_name';

  /// Relative pathname of the compiled production executable.
  static const executable_relative_path = 'Contents/MacOS/rudra';

  /// Absolute pathname of the installed production executable.
  static const executable_path = '$bundle_directory/$executable_relative_path';

  /// Suffix identifying the app after the installer retires its live path.
  static const retired_bundle_suffix = '.removing';

  /// Suffix identifying the protected confirmation of native unregistration.
  static const removal_receipt_suffix = '.removed';

  /// Per-user service operation lock in the user's Library directory.
  static const service_lock_name = '.rudra-service.lock';

  /// Filename of the machine-wide workflow persistence database.
  static const database_name = 'rudra.sqlite';

  /// Absolute production location of the shared SQLite database.
  static const database_path = '$data_directory/$database_name';

  /// Persistent machine-wide coordination file shared by host execution
  /// and administrator-controlled installation.
  ///
  /// The file resides outside the managed Rudra data directory and
  /// remains present across per-user installation and removal.
  static const installation_lock = '/private/var/db/rudra-install.lock';

  /// Name of the shared runtime parent in the data directory.
  static const runtime_name = 'runtime';

  /// Filename of the persistent per-user host ownership lock.
  static const lock_name = 'rudra.lock';

  /// Filename of the native per-user Unix-domain socket.
  static const socket_name = 'rudra.sock';

  /// Administrator-owned parent of the private per-user runtime directories.
  static const runtime_directory = '$data_directory/$runtime_name';

  /// Returns the private runtime pathname for the supplied native [uid].
  static String user_runtime(int uid) => '$runtime_directory/$uid';
}
