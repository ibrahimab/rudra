import 'dart:io';

/// Recognizes the single standard macOS ACL denying deletion to everyone.
///
/// Callers first validate the directory's owner, mode and canonical path.
/// Other ACL entries and unavailable native observations provide no exception
/// to the caller's normal ACL policy.
bool darwin_has_only_delete_protection_acl(String path) {
  final result = Process.runSync(
    '/bin/ls',
    ['-lde', path],
    environment: const {'LC_ALL': 'C'},
  );
  if (result.exitCode != 0 || result.stdout is! String) return false;

  final lines = (result.stdout as String).trimRight().split('\n');
  if (lines.length != 2) return false;

  return switch (lines.last.trim()) {
    '0: group:everyone deny delete' ||
    '0: everyone deny delete' ||
    '0: ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C deny delete' => true,
    _ => false,
  };
}
