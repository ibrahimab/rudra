import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'inspection_diagnostic.dart';
import 'inspection_diagnostics_snapshot.dart';

/// Derived hierarchical group of inspection diagnostic records.
///
/// The group path identifies a shared lexical location. It does not
/// establish that inspection of that ancestor itself failed.
///
/// Example:
/// ```dart
/// final snapshot = InspectionDiagnosticsSnapshot(
///   execution_id: 1,
///   base: TargetPath('/workspace'),
///   is_final: false,
///   records: [
///     InspectionDiagnostic(
///       issue: InspectionIssue(
///         code: TargetInspectionErrorCode.permissionDenied,
///         operation: TargetInspectionOperation.inspect,
///         path: TargetPath('/workspace/private/file'),
///         message: 'Permission denied.',
///       ),
///       count: 3,
///     ),
///   ],
/// );
///
/// final groups = const InspectionDiagnosticsGrouping().group(
///   snapshot,
///   path_semantics: const PosixTargetPathSemantics(),
/// ); // returns: List<InspectionDiagnosticGroup>
///
/// assert(groups.single.count == 3);
/// assert(!groups.single.is_aggregate);
/// ```
final class InspectionDiagnosticGroup {
  InspectionDiagnosticGroup._({
    required this.path,
    required Iterable<InspectionDiagnostic> records,
  }) : records = List<InspectionDiagnostic>.unmodifiable(records);

  /// Shared lexical location of the affected records.
  final TargetPath path;

  /// Exact underlying diagnostic aggregates retained for expansion.
  final List<InspectionDiagnostic> records;

  /// Error category shared by all underlying records.
  TargetInspectionErrorCode get code => records.first.issue.code;

  /// Failed operation shared by all underlying records.
  TargetInspectionOperation get operation => records.first.issue.operation;

  /// Exact number of failed observations represented by this group.
  late final int count = records.fold<int>(
    0,
    (total, record) => total + record.count,
  );

  /// Whether this group represents multiple distinct affected paths.
  ///
  /// False identifies a single affected path rather than a derived
  /// common ancestor.
  bool get is_aggregate => records.length > 1;
}

/// Derives hierarchical inspection groups without filesystem I/O.
///
/// Partitions preserve error category, failed operation and the first
/// path component relative to the requested base. Each partition is
/// collapsed to the deepest common ancestor of its affected paths.
///
/// Example:
/// ```dart
/// InspectionDiagnostic denial(String path, int count) =>
///     InspectionDiagnostic(
///       issue: InspectionIssue(
///         code: TargetInspectionErrorCode.permissionDenied,
///         operation: TargetInspectionOperation.openTraversalDirectory,
///         path: TargetPath(path),
///         message: 'Permission denied.',
///       ),
///       count: count,
///     );
///
/// final snapshot = InspectionDiagnosticsSnapshot(
///   execution_id: 1,
///   base: TargetPath('/home'),
///   is_final: false,
///   records: [
///     denial('/home/Pictures/Private/A', 10),
///     denial('/home/Pictures/Private/B', 10),
///     denial('/home/Downloads/A', 12),
///   ],
/// );
///
/// final groups = const InspectionDiagnosticsGrouping().group(
///   snapshot,
///   path_semantics: const PosixTargetPathSemantics(),
/// ); // returns: List<InspectionDiagnosticGroup>
///
/// assert(groups.length == 2);
/// assert(groups.first.path.value == '/home/Pictures/Private');
/// assert(groups.first.count == 20);
/// ```
final class InspectionDiagnosticsGrouping {
  /// Creates a stateless grouping capability.
  const InspectionDiagnosticsGrouping();

  /// Groups the records of [snapshot] using [path_semantics].
  ///
  /// Paths outside the base, or whose lexical relationship cannot
  /// be established, retain their exact observed paths.
  ///
  /// Returns immutable groups ordered by category, operation,
  /// descending occurrence count and exact path spelling.
  ///
  /// Throws [ArgumentError] when the requested base cannot be
  /// interpreted using the supplied path semantics.
  List<InspectionDiagnosticGroup> group(
    InspectionDiagnosticsSnapshot snapshot, {
    required TargetPathSemantics path_semantics,
  }) {
    final base = snapshot.base;

    path_semantics.components(base);

    final partitions =
        <
          (TargetInspectionErrorCode, TargetInspectionOperation, bool, String),
          _DiagnosticPartition
        >{};

    for (final record in snapshot.records) {
      final issue = record.issue;

      final relative = _relative_components(base, issue.path, path_semantics);

      final branch = relative == null || relative.isEmpty
          ? null
          : relative.first;

      // Distinguish scope-relative branches from independent exact
      // paths, even when their textual representations happen to match.
      final key = (
        issue.code,
        issue.operation,
        branch != null,
        branch ?? issue.path.value,
      );

      final partition = partitions.putIfAbsent(key, _DiagnosticPartition.new);

      partition.add(record, relative: branch == null ? null : relative);
    }

    final groups = partitions.values
        .map((partition) => partition.capture(base, path_semantics))
        .toList();

    groups.sort(_compare_groups);

    return List<InspectionDiagnosticGroup>.unmodifiable(groups);
  }

  /// Establishes the lexical relationship of [path] to [base].
  ///
  /// Returns null when the path cannot be safely interpreted as
  /// relative to the requested base.
  List<String>? _relative_components(
    TargetPath base,
    TargetPath path,
    TargetPathSemantics semantics,
  ) {
    try {
      return semantics.relative_components(base, path);
    } on ArgumentError {
      // Preserve diagnostics even when their affected paths cannot
      // participate in ordinary scope-relative grouping.
      return null;
    }
  }

  /// Orders groups by category, operation, count and path.
  ///
  /// The final path comparison establishes deterministic ordering
  /// independently of observation arrival order.
  int _compare_groups(
    InspectionDiagnosticGroup left,
    InspectionDiagnosticGroup right,
  ) {
    final category = left.code.index.compareTo(right.code.index);

    if (category != 0) {
      return category;
    }

    final operation = left.operation.index.compareTo(right.operation.index);

    if (operation != 0) {
      return operation;
    }

    final count = right.count.compareTo(left.count);

    if (count != 0) {
      return count;
    }

    return left.path.value.compareTo(right.path.value);
  }
}

/// Temporary grouping partition with a progressively reduced
/// common path prefix.
///
/// The original diagnostic aggregates remain unchanged.
final class _DiagnosticPartition {
  final List<InspectionDiagnostic> _records = [];

  List<String>? _common_components;

  /// Adds [record] and reduces the common path prefix when applicable.
  ///
  /// A null [relative] identifies an independent exact-path partition.
  void add(InspectionDiagnostic record, {required List<String>? relative}) {
    _records.add(record);

    if (relative == null) {
      return;
    }

    final common = _common_components;

    if (common == null) {
      _common_components = List<String>.of(relative);

      return;
    }

    final length = _shared_prefix_length(common, relative);

    // Every additional path can preserve or shorten the established
    // common ancestor, but it cannot extend it.
    common.removeRange(length, common.length);
  }

  /// Returns an immutable group using [base] and [semantics].
  ///
  /// Single-record partitions preserve the exact affected path.
  /// Multiple-record partitions use their established common prefix.
  InspectionDiagnosticGroup capture(
    TargetPath base,
    TargetPathSemantics semantics,
  ) {
    final common = _common_components;

    if (_records.length == 1 || common == null) {
      return InspectionDiagnosticGroup._(
        path: _records.first.issue.path,
        records: _records,
      );
    }

    var path = base;

    for (final component in common) {
      path = semantics.child(path, component);
    }

    return InspectionDiagnosticGroup._(path: path, records: _records);
  }

  /// Returns the number of consecutive matching components shared
  /// by [left] and [right], starting at their first component.
  ///
  /// Example:
  /// ```text
  /// Left:    Pictures / Private / A
  /// Right:   Pictures / Private / B
  ///          <----------------->
  ///          Shared length: 2
  /// ```
  int _shared_prefix_length(List<String> left, List<String> right) {
    var length = 0;

    while (length < left.length && length < right.length) {
      if (left[length] != right[length]) {
        break;
      }

      length++;
    }

    return length;
  }
}
