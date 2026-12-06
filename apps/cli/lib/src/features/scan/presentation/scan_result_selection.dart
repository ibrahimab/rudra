import 'package:rudra_sdk/rudra_sdk.dart';

/// Immutable cursor and selection over a fixed historical ranking.
///
/// Indices always refer to the original ranking order. Moving the cursor
/// does not alter selection. Selection never implies approval.
///
/// Example:
/// ```dart
/// final state = ScanResultSelection(count: 2);
/// final selected = state.move(1).toggle();
/// assert(selected.selected.single == 1 && state.selected.isEmpty);
/// ```
final class ScanResultSelection {
  /// Starts with the first result focused and no files selected.
  ///
  /// [count] is the number of ranked files and must be nonnegative.
  ScanResultSelection({required int count}) : this._(count, 0, const {});

  /// Creates an immutable successor with validated count.
  ScanResultSelection._(this.count, this.cursor, Set<int> selected)
    : selected = Set.unmodifiable(selected) {
    RangeError.checkNotNegative(count);
  }

  /// Number of historical ranked entries.
  final int count;

  /// Focused index, or zero when no entries exist.
  final int cursor;

  /// Indices explicitly selected by the user.
  final Set<int> selected;

  /// Moves focus by [offset], clamping to the observed result range.
  ScanResultSelection move(int offset) => count == 0
      ? this
      : ScanResultSelection._(
          count,
          (cursor + offset).clamp(0, count - 1),
          selected,
        );

  /// Toggles the focused file without changing other selections.
  ScanResultSelection toggle() {
    if (count == 0) return this;
    final next = selected.toSet();
    if (!next.remove(cursor)) next.add(cursor);
    return ScanResultSelection._(count, cursor, next);
  }

  /// Creates explicit selection evidence from the original [report].
  ///
  /// Throws [ArgumentError] for an empty selection or mismatched ranking.
  PruneSelection to_prune_selection(ScanReport report) {
    if (report.largest_files.files.length != count) {
      throw ArgumentError('Scan selection does not match the ranking.');
    }
    return PruneSelection(
      target_id: report.target_id,
      files: [
        for (final (index, file) in report.largest_files.files.indexed)
          if (selected.contains(index))
            FilesystemEntry(
              path: file.path,
              kind: FilesystemEntryKind.regularFile,
              metadata:
                  file.observed_metadata ??
                  FilesystemMetadata(
                    identity: file.identity,
                    logical_size_bytes: file.logical_size_bytes,
                    allocated_size_bytes: file.allocated_size_bytes,
                  ),
            ),
      ],
    );
  }
}
