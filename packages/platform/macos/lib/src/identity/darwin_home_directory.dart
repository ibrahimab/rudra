import 'dart:io';

import 'darwin_directory_services.dart';

/// Resolves the configured home directory of a native macOS account.
///
/// Resolution uses the operating-system identity directory rather than
/// environment variables or conventional filesystem locations.
///
/// Construction performs no native operations.
///
/// The returned pathname describes the configured account attribute.
/// Filesystem existence, canonicalization, ownership and permissions
/// remain the responsibility of the consuming capability.
///
/// Example:
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// Future<void> main() async {
///   final services = DarwinDirectoryServices(); // returns: DarwinDirectoryServices
///   final user = await services.resolve_user('alice');
///
///   final resolver = DarwinHomeDirectory(); // returns: DarwinHomeDirectory
///   final home = await resolver.resolve(user);
///   // returns: the selected user’s validated home directory
///
///   print(home); // prints: the resolved home directory
/// }
/// ```
final class DarwinHomeDirectory {
  /// Creates an inactive native home directory resolver.
  ///
  /// [run] optionally substitutes native process execution.
  DarwinHomeDirectory({DarwinProcessRunner? run}) : _run = run ?? _run_native;

  /// Executes native identity directory queries.
  final DarwinProcessRunner _run;

  /// Absolute pathname of the native directory cache executable.
  static const _executable = '/usr/bin/dscacheutil';

  /// Resolves the configured home directory of [user].
  ///
  /// Verifies the returned account name, UID and primary GID against
  /// the supplied native identity.
  ///
  /// Returns an absolute, lexically unambiguous pathname.
  ///
  /// Throws [DarwinDirectoryServicesException] when the account
  /// identity or home directory cannot be established reliably.
  ///
  /// Native process execution failures propagate.
  ///
  /// This operation performs no filesystem modification.
  Future<String> resolve(DarwinUserIdentity user) async {
    if (user.uid <= 0 || user.primary_gid < 0) {
      throw const DarwinDirectoryServicesException(
        'Home directory resolution requires a valid non-root account.',
      );
    }

    final result = await _run(_executable, [
      '-q',
      'user',
      '-a',
      'uid',
      user.uid.toString(),
    ]);

    if (result.exitCode != 0) {
      throw DarwinDirectoryServicesException(
        'Home directory resolution failed with exit status '
        '${result.exitCode}: ${result.stderr.toString().trim()}',
      );
    }

    final output = result.stdout;

    if (output is! String) {
      throw const DarwinDirectoryServicesException(
        'Unexpected native account record representation.',
      );
    }

    final name = _read_attribute(output, 'name');
    final uid = _read_attribute(output, 'uid');
    final gid = _read_attribute(output, 'gid');

    // Confirm that numeric lookup resolves the same account
    // previously established through trusted identity resolution.
    if (name != user.name ||
        uid != user.uid.toString() ||
        gid != user.primary_gid.toString()) {
      throw const DarwinDirectoryServicesException(
        'Native home directory account identity is inconsistent.',
      );
    }

    final home = _read_attribute(output, 'dir');

    _validate_path(home);

    return home;
  }

  /// Extracts exactly one [attribute] from the native account [output].
  ///
  /// Preserves spaces within attribute values, including home directory
  /// pathnames containing spaces.
  ///
  /// Throws [DarwinDirectoryServicesException] for missing, empty
  /// or ambiguous attributes.
  String _read_attribute(String output, String attribute) {
    final prefix = '$attribute:';

    final matches = output
        .split('\n')
        .where((line) => line.startsWith(prefix))
        .toList();

    if (matches.length != 1) {
      throw DarwinDirectoryServicesException(
        'Missing or ambiguous native account attribute: $attribute.',
      );
    }

    final value = matches.single
        .substring(prefix.length)
        .replaceFirst(RegExp(r'^[ \t]+'), '');

    if (value.isEmpty) {
      throw DarwinDirectoryServicesException(
        'Empty native account attribute: $attribute.',
      );
    }

    return value;
  }

  /// Validates the lexical representation of a configured home [path].
  ///
  /// Rejects relative paths, the filesystem root, traversal components,
  /// redundant separators and control characters.
  ///
  /// Does not inspect the filesystem or follow symbolic links.
  ///
  /// Throws [DarwinDirectoryServicesException] for invalid paths.
  void _validate_path(String path) {
    if (!path.startsWith('/') ||
        path == '/' ||
        path.trim() != path ||
        path.codeUnits.any((unit) => unit < 32 || unit == 127) ||
        path
            .substring(1)
            .split('/')
            .any(
              (component) =>
                  component.isEmpty || component == '.' || component == '..',
            )) {
      throw DarwinDirectoryServicesException(
        'Invalid configured native home directory: $path.',
      );
    }
  }
}

/// Executes a native [executable] with explicit [arguments].
///
/// Returns the original completed process result.
///
/// Throws [UnsupportedError] outside macOS.
/// Native process execution failures propagate.
Future<ProcessResult> _run_native(String executable, List<String> arguments) {
  if (!Platform.isMacOS) {
    throw UnsupportedError('Darwin home directory resolution requires macOS.');
  }

  return Process.run(
    executable,
    arguments,
    runInShell: false,
    environment: const {'LC_ALL': 'C'},
  );
}
