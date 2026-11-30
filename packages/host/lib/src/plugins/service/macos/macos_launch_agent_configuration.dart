import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Immutable configuration of the managed Rudra macOS LaunchAgent.
///
/// Defines the complete native property list owned by Rudra.
///
/// The executable, service label, execution arguments and automatic
/// restart policy are fixed by the application.
///
/// Automatic login startup is the only configurable property
/// supported by the initial implementation.
///
/// Construction, rendering and recognition perform no native operations.
///
/// Example:
/// ```dart
/// const configuration = MacOsLaunchAgentConfiguration();
///
/// print(configuration.render());
/// print(configuration.start_on_login);
/// ```
final class MacOsLaunchAgentConfiguration {
  /// Creates the managed service configuration.
  ///
  /// [start_on_login] explicitly determines whether launchd should
  /// request execution when the service definition is loaded.
  ///
  /// Defaults to false.
  const MacOsLaunchAgentConfiguration({this.start_on_login = false});

  /// Native Rudra host service identifier.
  static const label = 'nl.ingeniousdev.rudra.host';

  /// Filename of the managed native service configuration.
  static const file_name = '$label.plist';

  /// Absolute pathname of the installed production executable.
  static const executable_path = MacOsResourceLayout.executable_path;

  /// Native process creation mask, equivalent to POSIX 0007.
  ///
  /// Preserves shared group accessibility while excluding permissions
  /// for unrelated operating-system users.
  ///
  /// Property list integer values use decimal notation.
  static const creation_mask = 0x007;

  /// Whether execution is requested when launchd loads the definition.
  ///
  /// This includes loading during user login and explicit registration.
  ///
  /// Native activation policy may independently prevent execution.
  final bool start_on_login;

  /// Renders the complete canonical XML property list.
  ///
  /// Returns deterministic configuration content for the selected policy.
  ///
  /// No shell command, detached child process, root identity or
  /// automatic restart mechanism is configured.
  ///
  /// The managed process executes the existing foreground host runtime
  /// directly under native launchd supervision.
  String render() {
    final run_at_load = start_on_login ? '<true/>' : '<false/>';

    return '''
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$label</string>
    <key>ProgramArguments</key>
    <array>
        <string>$executable_path</string>
        <string>host</string>
        <string>start</string>
        <string>--foreground</string>
    </array>
    <key>RunAtLoad</key>
    $run_at_load
    <key>KeepAlive</key>
    <false/>
    <key>Umask</key>
    <integer>$creation_mask</integer>
</dict>
</plist>
''';
  }

  /// Recognizes canonical Rudra service configuration [content].
  ///
  /// Returns the corresponding immutable configuration when the
  /// complete content matches a supported Rudra-generated definition.
  ///
  /// Returns null for externally modified, unsupported or otherwise
  /// incompatible content.
  ///
  /// This is deliberately not a general-purpose property list parser.
  /// Semantically equivalent but externally reformatted property lists
  /// are not recognized as canonical managed configuration.
  ///
  /// Example:
  /// ```dart
  /// const original = MacOsLaunchAgentConfiguration(
  ///   start_on_login: true,
  /// );
  ///
  /// final recognized = MacOsLaunchAgentConfiguration.recognize(
  ///   original.render(),
  /// );
  ///
  /// assert(recognized?.start_on_login == true);
  /// ```
  static MacOsLaunchAgentConfiguration? recognize(String content) {
    const manual = MacOsLaunchAgentConfiguration();

    if (content == manual.render()) {
      return manual;
    }

    const automatic = MacOsLaunchAgentConfiguration(start_on_login: true);

    if (content == automatic.render()) {
      return automatic;
    }

    return null;
  }
}
