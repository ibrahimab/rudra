import 'dart:io';

import 'package:rudra_host/src/prune/macos/macos_prune_mutation.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';
import 'package:test/test.dart';

/// Verifies native read-only revalidation and the production removal block.
void main() {
  test(
    'macOS refuses removal of a reviewed sparse file and rejects symlinks',
    () async {
      final directory = await Directory('/private/tmp')
          .createTemp('rudra-native-prune-');
      addTearDown(() => directory.delete(recursive: true));
      final parent = await Directory('${directory.path}/parent').create();
      final file = File('${parent.path}/sparse');
      final writer = await file.open(mode: FileMode.writeOnly);
      try {
        await writer.truncate(128 * 1024 * 1024);
      } finally {
        await writer.close();
      }

      final mutation = MacOsPruneMutation(inspector: MacOsTargetInspector());
      final checked = await mutation.inspect(TargetPath(file.path));
      expect(checked.issue, isNull);
      final entry = checked.current!;
      expect(entry.kind, FilesystemEntryKind.regularFile);
      expect(entry.metadata.logical_size_bytes, 128 * 1024 * 1024);
      expect(
        entry.metadata.allocated_size_bytes,
        lessThan(entry.metadata.logical_size_bytes!),
      );
      expect(mutation.supports_identity_bound_removal, isFalse);
      final blocked = await mutation.remove(entry);
      expect(blocked.status, PruneFileStatus.blocked);
      expect(blocked.issue, PruneIssue.safeguard_unavailable);
      expect(await file.exists(), isTrue);

      final link = await Link('${directory.path}/link').create(file.path);
      final checked_link = await mutation.inspect(TargetPath(link.path));
      expect(checked_link.issue, PruneIssue.symbolic_link);
      expect(checked_link.current!.kind, FilesystemEntryKind.symbolicLink);
      final alias = await Link('${directory.path}/alias').create(parent.path);
      final checked_alias = await mutation.inspect(
        TargetPath('${alias.path}/sparse'),
      );
      expect(checked_alias.issue, PruneIssue.symbolic_link);
      expect(checked_alias.current, isNull);
      expect(await file.exists(), isTrue);
    },
    skip: !Platform.isMacOS,
  );
}
