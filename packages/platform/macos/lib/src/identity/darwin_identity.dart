import 'dart:ffi';
import 'dart:io';

/// Resolves the effective UID of the current macOS process through Darwin.
///
/// Throws [UnsupportedError] outside macOS. Binding failures propagate.
///
/// Example:
/// ```dart
/// import 'package:rudra_platform_macos/rudra_platform_macos.dart';
///
/// void main() {
///   final uid = macos_effective_uid(); // returns: the current process’s effective UID
///   print(macos_user_id(uid)); // prints: the formatted identity, for example macos-uid:501
/// }
/// ```
int macos_effective_uid() {
  if (!Platform.isMacOS) {
    throw UnsupportedError('Rudra native identities require macOS.');
  }
  return _geteuid();
}

/// Native effective user identity lookup.
final _geteuid = DynamicLibrary.process()
    .lookupFunction<Uint32 Function(), int Function()>('geteuid');

/// Formats a trusted [uid] in the shared host and peer identity namespace.
String macos_user_id(int uid) => 'macos-uid:$uid';
