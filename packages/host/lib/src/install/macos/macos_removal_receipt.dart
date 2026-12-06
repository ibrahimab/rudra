import 'dart:convert';
import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import '../../storage/macos/macos_storage_validation.dart';

/// Administrator-owned evidence of native login confirmation.
///
/// A missing bundle alone is ambiguous. The receipt allows verification and
/// retries after the app has been retired, including a later data purge.
///
/// A removal retry can read verified account and bundle evidence after the
/// original bundle has been retired. An existing .tmp sibling instead reports
/// an interrupted publication.
///
/// `receipt_path` is the provisioned receipt path selected by macOS removal
/// composition.
///
/// Example:
/// ```dart
/// final receipt = MacOsRemovalReceipt(receipt_path, const MacOsStorageValidation());
/// final preserved = await receipt.read();
/// final former_users = preserved?.users ?? {};
/// ```
final class MacOsRemovalReceipt {
  /// Configures the receipt without opening or creating a file.
  ///
  /// [path] selects the receipt within the administrator-controlled boundary.
  /// [validation] supplies that boundary and the expected owner.
  /// The removal coordinator serializes writes and deletion.
  const MacOsRemovalReceipt(this.path, this.validation);

  /// Absolute receipt path. The sibling with a .tmp suffix is reserved for
  /// publication.
  final String path;

  /// Checks ancestor safety and supplies the expected administrator UID.
  final MacOsStorageValidation validation;

  String get _temporary_path => '$path.tmp';

  /// Returns the version-one account set and app manifest, or null if absent.
  ///
  /// Checks native ownership, mode, ACL, link count, and file type before
  /// reading. Throws [FileSystemException] for unsafe or malformed evidence
  /// or when a staging file indicates interrupted publication.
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

  /// Publishes a version-one receipt for a verified native removal operation.
  ///
  /// [users] are the accounts with confirmed login retirement.
  /// [manifest] is the verified bundle evidence that removal will consume.
  ///
  /// Requires a safe directory boundary and rejects an unsafe existing receipt
  /// or staging path. Writes a private staging file and renames it into place.
  /// Native and I/O failures propagate to the installation coordinator.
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

  /// Revalidates the receipt before deleting it. An absent receipt is already
  /// satisfied. Inspection and delete failures propagate.
  Future<void> remove() async {
    if (await read() != null) File(path).deleteSync();
  }
}
