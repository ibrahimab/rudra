import 'dart:io';

/// Identifies an existing production executable bundle.
///
/// The descriptor refers to compiled filesystem artifacts rather
/// than a build command or compiler output.
///
/// Construction does not inspect, compile, execute or modify the
/// supplied resources.
///
/// Trusted installation composition supplies an administrator-approved
/// source whose contents and controlling identities are trusted.
///
/// Example:
/// ```dart
/// import 'dart:io';
///
/// import 'package:rudra_host/src/install/steps/executable/host_executable_bundle.dart';
///
/// void main() {
///   final bundle = HostExecutableBundle(
///     directory: Directory('/workspace/rudra/build/rudra-cli/bundle'),
///   ); // returns: HostExecutableBundle
///
///   print(bundle.directory_path); // prints: /workspace/rudra/build/rudra-cli/bundle
/// }
/// ```
final class HostExecutableBundle {
  /// Retains the pathname of the supplied [directory].
  ///
  /// The native provisioner validates the absolute, canonical
  /// location and actual bundle contents before installation.
  HostExecutableBundle({required Directory directory})
    : directory_path = directory.path;

  /// Pathname of the existing executable bundle source.
  final String directory_path;
}
