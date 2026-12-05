import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Represents an immutable regular-file ranking candidate.
///
/// The path and metadata describe a historical filesystem
/// observation rather than a live filesystem reference.
///
/// Multiple paths may identify the same filesystem object.
/// Neither logical nor allocated size establishes reclaimable
/// storage.
///
/// Example:
/// ```dart
/// import 'package:rudra_analysis/rudra_analysis.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final file = RankedFile(
///     path: TargetPath('/workspace/archive.bin'),
///     logical_size_bytes: 4096,
///     allocated_size_bytes: 8192,
///   ); // returns: RankedFile
///
///   print(file.logical_size_bytes); // prints: 4096
/// }
/// ```
final class RankedFile {
  /// Creates a ranked file representation.
  ///
  /// [path] identifies the observed target-native entry.
  ///
  /// [logical_size_bytes] supplies the known logical size.
  ///
  /// [allocated_size_bytes] supplies the observed allocation,
  /// when available.
  ///
  /// [identity] optionally identifies the observed filesystem object.
  ///
  /// Throws [ArgumentError] for negative size values.
  ///
  /// Construction performs no filesystem operations.
  RankedFile({
    required this.path,
    required this.logical_size_bytes,
    this.allocated_size_bytes,
    this.identity,
  }) {
    if (logical_size_bytes < 0) {
      throw ArgumentError.value(
        logical_size_bytes,
        'logical_size_bytes',
        'Logical size must not be negative.',
      );
    }

    if (allocated_size_bytes != null && allocated_size_bytes! < 0) {
      throw ArgumentError.value(
        allocated_size_bytes,
        'allocated_size_bytes',
        'Allocated size must not be negative.',
      );
    }
  }

  /// Observed target-native filesystem path.
  final TargetPath path;

  /// Observed logical file size in bytes.
  final int logical_size_bytes;

  /// Observed allocated size in bytes, when available.
  final int? allocated_size_bytes;

  /// Observed filesystem object identity, when available.
  final FilesystemIdentity? identity;
}
