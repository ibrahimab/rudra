import 'dart:convert';
import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../storage/macos/macos_storage_validation.dart';

/// Administrator-owned evidence of native login confirmation.
///
/// A missing bundle alone is ambiguous. The receipt allows verification and
/// retries after the app has been retired, including a later data purge.
final class MacOsRemovalReceipt {
  const MacOsRemovalReceipt(this.path, this.validation);

  final String path;
  final MacOsStorageValidation validation;

  String get _temporary_path => '$path.tmp';

  Future<({Set<DarwinUserIdentity> users, Map<String, String> manifest})?>
  read() async {
    await validation.validate_ancestor_boundary();
    if (MacOsStorageValidation.inspect_entry(_temporary_path) != null) {
      throw FileSystemException(
        'Interrupted removal receipt publication.',
        _temporary_path,
      );
    }
    final resource = MacOsStorageValidation.inspect_entry(path);
    if (resource == null) return null;
    final metadata = resource.metadata;
    if (resource.has_extended_acl ||
        metadata.type != DarwinFileType.regular_file ||
        metadata.uid != validation.administrator_uid ||
        metadata.links != 1 ||
        metadata.permissions != DarwinMode.owner_read_write) {
      throw FileSystemException('Unsafe Rudra removal receipt.', path);
    }
    try {
      final data =
          jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
      if (data['version'] != 1) throw const FormatException('Unknown version');
      final users = (data['users'] as List).map((value) {
        final user = value as Map<String, dynamic>;
        return (
          name: user['name'] as String,
          uid: user['uid'] as int,
          primary_gid: user['gid'] as int,
        );
      }).toSet();
      final manifest = Map<String, String>.from(data['manifest'] as Map);
      return (users: users, manifest: manifest);
    } catch (error) {
      throw FileSystemException('Invalid Rudra removal receipt: $error', path);
    }
  }

  Future<void> write(
    Iterable<DarwinUserIdentity> users,
    Map<String, String> manifest,
  ) async {
    await read();
    final native = DarwinFlock();
    final descriptor = native.try_acquire(
      _temporary_path,
      mode: DarwinLockMode.exclusive,
      file_policy: DarwinLockFilePolicy.create_new,
    );
    if (descriptor == null) {
      throw FileSystemException(
        'Cannot create removal receipt.',
        _temporary_path,
      );
    }
    final temporary = File(_temporary_path);
    try {
      native.set_permissions(
        descriptor: descriptor,
        path: _temporary_path,
        permissions: DarwinMode.owner_read_write,
      );
      temporary.writeAsStringSync(
        jsonEncode({
          'version': 1,
          'users': [
            for (final user in users)
              {'name': user.name, 'uid': user.uid, 'gid': user.primary_gid},
          ],
          'manifest': manifest,
        }),
        flush: true,
      );
      temporary.renameSync(path);
    } finally {
      native.release(descriptor: descriptor, path: _temporary_path);
      if (temporary.existsSync()) temporary.deleteSync();
    }
  }

  Future<void> remove() async {
    if (await read() != null) File(path).deleteSync();
  }
}
