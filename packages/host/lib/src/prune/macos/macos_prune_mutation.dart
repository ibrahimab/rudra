import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';

/// Native macOS pruning adapter with a fail-closed removal boundary.
///
/// The native metadata probe rejects intermediate symlinks and observes leaf
/// symlinks. Darwin unlink APIs select a directory entry by name and supply
/// no expected-file condition. This adapter cannot enable removal on macOS.
///
/// Run on macOS and borrow the read-only inspector from host composition.
///
/// Example:
/// ```dart
/// final mutation = MacOsPruneMutation(inspector: MacOsTargetInspector());
/// assert(!mutation.supports_identity_bound_removal);
/// ```
final class MacOsPruneMutation implements PruneMutation {
  /// Borrows [inspector] for native no-follow verification.
  const MacOsPruneMutation({required MacOsTargetInspector inspector})
    : _inspector = inspector;

  /// Read-only metadata source. Mutation is a separate capability.
  final MacOsTargetInspector _inspector;

  /// Whether supported native calls can bind removal to reviewed identity.
  @override
  bool get supports_identity_bound_removal => false;

  /// Probes [path] natively without traversing any symbolic link.
  @override
  Future<PruneCheck> inspect(TargetPath path) async {
    try {
      final current = await _inspector.inspect_without_following_links(path);
      return PruneCheck(
        current: current,
        issue: current.kind == FilesystemEntryKind.symbolicLink
            ? PruneIssue.symbolic_link
            : null,
      );
    } on TargetInspectionException catch (error) {
      return PruneCheck(
        issue: switch (error.code) {
          TargetInspectionErrorCode.symbolicLinkLoop =>
            PruneIssue.symbolic_link,
          TargetInspectionErrorCode.notFound => PruneIssue.missing,
          TargetInspectionErrorCode.permissionDenied =>
            PruneIssue.permission_denied,
          _ => PruneIssue.unverifiable,
        },
      );
    }
  }

  /// Refuses [reviewed] because Darwin cannot enforce the expected identity.
  ///
  /// Holding a file or directory descriptor does not bind the name that
  /// `unlinkat` would resolve. No removal or relocation syscall is issued.
  @override
  Future<PruneFileOutcome> remove(FilesystemEntry reviewed) async =>
      const PruneFileOutcome(
        status: PruneFileStatus.blocked,
        issue: PruneIssue.safeguard_unavailable,
      );
}
