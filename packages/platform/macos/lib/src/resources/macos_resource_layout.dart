/// Defines the macOS runtime locations shared by host and communication.
///
/// Example:
/// ```dart
/// final runtime = MacOsResourceLayout.user_runtime(macos_effective_uid());
/// print(runtime);
/// ```
abstract final class MacOsResourceLayout {
  /// Administrator-controlled macOS application support location.
  static const application_support_directory = '/Library/Application Support';

  /// Machine-wide data directory, provisioned by an administrator.
  static const data_directory = '$application_support_directory/Rudra';

  /// Name of the administrator-controlled executable bundle directory.
  static const bundle_name = 'Rudra-bundle';

  /// Machine-wide executable bundle location.
  ///
  /// Kept separate from group-writable application persistence.
  static const bundle_directory = '$application_support_directory/$bundle_name';

  /// Relative pathname of the compiled production executable.
  static const executable_relative_path = 'bin/rudra';

  /// Absolute pathname of the installed production executable.
  static const executable_path = '$bundle_directory/$executable_relative_path';

  /// Filename of the machine-wide workflow persistence database.
  static const database_name = 'rudra.sqlite';

  /// Absolute production location of the shared SQLite database.
  static const database_path = '$data_directory/$database_name';

  /// Persistent machine-wide coordination file shared by host execution
  /// and administrator-controlled installation.
  ///
  /// The file resides outside the managed Rudra data directory and
  /// remains present across installation and uninstallation.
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
