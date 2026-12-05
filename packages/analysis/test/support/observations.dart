import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

/// Creates a synthetic successful filesystem observation.
///
/// [path] identifies the observed entry.
/// [size] and [allocated] supply optional observed sizes.
/// [identity] optionally identifies the filesystem object.
/// [kind] defaults to a regular file.
///
/// Returns an immutable observation without accessing a filesystem.
FilesystemObservation observed(
  String path,
  int? size, {
  int? allocated,
  FilesystemIdentity? identity,
  FilesystemEntryKind kind = FilesystemEntryKind.regularFile,
}) {
  return FilesystemObservation.success(
    FilesystemEntry(
      path: TargetPath(path),
      kind: kind,
      metadata: FilesystemMetadata(
        logical_size_bytes: size,
        allocated_size_bytes: allocated,
        identity: identity,
      ),
    ),
  );
}

/// Returns a synthetic permission-denied inspection observation.
///
/// Represents an unsuccessful inspection without performing I/O.
FilesystemObservation inspection_failure() {
  return FilesystemObservation.failure(
    InspectionIssue(
      path: TargetPath('/unknown'),
      operation: TargetInspectionOperation.inspect,
      code: TargetInspectionErrorCode.permissionDenied,
      message: 'Fixture inspection failure.',
    ),
  );
}
