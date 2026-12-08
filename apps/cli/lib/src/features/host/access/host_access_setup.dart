import 'dart:io';

import 'package:rudra_sdk/rudra_sdk.dart';

/// Coordinates optional filesystem access setup across local CLI invocations.
///
/// The prompt records a presentation preference in the current user's home.
/// It supplies no evidence about the host's effective filesystem access.
/// Native account, installed application and settings actions are injected.
///
/// Example:
/// ```dart
/// final setup = HostAccessSetup(
///   resolve_home: () async => null,
///   is_interactive: () => false,
///   confirm: (_) async => false,
///   open_settings: () async => false,
///   installed_app: '/Library/Application Support/Rudra.app',
///   output: StringBuffer(),
/// );
/// assert(!await setup.offer());
/// ```
final class HostAccessSetup {
  /// Borrows the current-user resolver, terminal policy and settings adapter.
  ///
  /// [resolve_home] supplies the verified home only for an installed host and
  /// eligible user. [confirm] asks whether to open the Full Disk Access pane.
  /// [installed_app] is the app to add in System Settings. [output] receives
  /// manual setup instructions and recoverable diagnostics.
  const HostAccessSetup({
    required Future<String?> Function() resolve_home,
    required bool Function() is_interactive,
    required Future<bool> Function(String) confirm,
    required Future<bool> Function() open_settings,
    required String installed_app,
    required StringSink output,
  }) : _resolve_home = resolve_home,
       _is_interactive = is_interactive,
       _confirm = confirm,
       _open_settings = open_settings,
       _installed_app = installed_app,
       _output = output;

  /// Resolves the eligible user and ensures the application exists.
  final Future<String?> Function() _resolve_home;

  /// Whether this CLI invocation can present a consent question.
  final bool Function() _is_interactive;

  /// CLI confirmation mechanism.
  final Future<bool> Function(String) _confirm;

  /// Platform settings launch action.
  final Future<bool> Function() _open_settings;

  /// Installed application pathname shown in setup instructions.
  final String _installed_app;

  /// Destination for setup instructions.
  final StringSink _output;

  /// Short contextual action shown after a typed access denial.
  static const access_hint = 'Access setup: rudra host access';

  /// Offers setup once for this user, optionally only for a broad [scan_root].
  ///
  /// The filesystem root and the configured home qualify as broad scopes.
  /// Returns true if the user chose setup, so a scan can defer its traversal.
  /// Redirected invocations and runs whose offer was already recorded return
  /// false. Storage and native setup failures leave ordinary operations usable.
  Future<bool> offer({TargetPath? scan_root}) async {
    if (!_is_interactive()) return false;
    try {
      final home = await _resolve_home();
      if (home == null) return false;
      if (scan_root != null &&
          scan_root.value != home &&
          scan_root.value != '/') {
        return false;
      }

      // Exclusive creation lets independent CLI invocations agree on which one
      // presents the offer. An existing entry is never opened or overwritten.
      await _claim_offer(home);
    } on PathExistsException {
      return false;
    } catch (_) {
      _output.writeln('Could not save the access setup offer. $access_hint');
      return false;
    }

    _output.writeln(
      'Full Disk Access lets the installed Rudra Host scan more protected '
      'folders. Choose No to continue with current access.',
    );
    if (!await _confirm('Open Full Disk Access in System Settings?')) {
      return false;
    }

    await _show_settings(interactive: true);
    return true;
  }

  /// Presents setup instructions and opens settings on an interactive terminal.
  ///
  /// An explicit request works after the onboarding offer has been recorded.
  /// Returns false if the host is not installed or this user cannot run setup.
  /// Without a terminal, returns instructions without launching a GUI.
  Future<bool> show() async {
    final String? home;
    try {
      home = await _resolve_home();
    } catch (_) {
      _output.writeln(
        'Could not identify the installed Rudra Host for access setup.',
      );
      return false;
    }
    if (home == null) {
      _output.writeln(
        'Run access setup as the user of an installed Rudra Host.',
      );
      return false;
    }

    final interactive = _is_interactive();
    if (interactive) {
      try {
        await _claim_offer(home);
      } on PathExistsException {
        // Explicit setup remains available after either onboarding choice.
      } on FileSystemException {
        _output.writeln('Could not save the access setup preference.');
      }
    }
    await _show_settings(interactive: interactive);
    return true;
  }

  /// Claims the initial offer without writing or following an existing marker.
  Future<void> _claim_offer(String home) async {
    await File('$home/Library/.rudra-full-disk-access-offered')
        .create(exclusive: true);
  }

  /// Prints the manual path and optionally opens the Full Disk Access pane.
  Future<void> _show_settings({required bool interactive}) async {
    _output.writeln(
      'Open System Settings → Privacy & Security → Full Disk Access.',
    );
    _output.writeln('Add or enable $_installed_app.');
    _output.writeln(
      'Restart Rudra Host if it was running when you changed access.',
    );
    if (!interactive) return;

    try {
      if (await _open_settings()) return;
    } catch (_) {
      // The pane instructions above remain usable if native launch fails.
    }
    _output.writeln('Could not open Full Disk Access automatically.');
  }
}
