import 'dart:math' as math;

import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_widget.dart';

/// Converts inspection diagnostic facts into bounded terminal presentation.
///
/// Error categories and failed operations establish separate headings.
/// Derived ancestor groups display exact combined counts without implying
/// that inspection of the ancestor itself failed. Omitted groups remain
/// available in the original diagnostic snapshot.
///
/// Example:
/// ```dart
/// final snapshot = InspectionDiagnosticsSnapshot(
///   execution_id: 1,
///   base: TargetPath('/workspace'),
///   is_final: false,
///   records: const [],
/// );
/// final lines = const InspectionDiagnosticsPresenter().present(
///   snapshot,
///   path_semantics: const PosixTargetPathSemantics(),
///   row_budget: 8,
/// ); // returns: List<TerminalLine>
/// assert(lines.last.text == 'No inspection issues observed.');
/// ```
final class InspectionDiagnosticsPresenter {
  /// Creates a stateless diagnostic presenter without writing output.
  const InspectionDiagnosticsPresenter();

  /// Maximum number of simultaneously displayed error categories.
  static const _maximum_visible_categories = 2;

  /// Overall heading and potential overflow summary.
  static const _reserved_rows = 2;

  /// Category heading, operation heading and at least one path.
  static const _minimum_category_rows = 3;

  /// Operation heading and at least one path.
  static const _minimum_operation_rows = 2;

  /// Presents diagnostic facts from [snapshot].
  ///
  /// [path_semantics] interprets the target-native hierarchy.
  /// [row_budget] limits returned rows, including headings and overflow.
  /// Returns immutable lines. Throws [ArgumentError] for a budget smaller
  /// than five rows or incompatible requested-base path semantics.
  List<TerminalLine> present(
    InspectionDiagnosticsSnapshot snapshot, {
    required TargetPathSemantics path_semantics,
    required int row_budget,
  }) {
    if (row_budget < _reserved_rows + _minimum_category_rows) {
      throw ArgumentError.value(row_budget, 'row_budget', 'Insufficient rows.');
    }

    final lines = <TerminalLine>[
      const TerminalLine(
        'INSPECTION ISSUE BREAKDOWN',
        role: TerminalRole.heading,
      ),
    ];

    if (snapshot.count == 0) {
      lines.add(
        const TerminalLine(
          'No inspection issues observed.',
          role: TerminalRole.muted,
        ),
      );
      return List<TerminalLine>.unmodifiable(lines);
    }

    final groups = const InspectionDiagnosticsGrouping().group(
      snapshot,
      path_semantics: path_semantics,
    );
    final categories =
        <TargetInspectionErrorCode, List<InspectionDiagnosticGroup>>{};
    for (final group in groups) {
      categories.putIfAbsent(group.code, () => []).add(group);
    }

    final ordered = categories.entries.toList()
      ..sort(
        (left, right) =>
            _category_rank(left.key).compareTo(_category_rank(right.key)),
      );
    final available = row_budget - _reserved_rows;

    // Admit only categories that can display a complete operation heading
    // and at least one affected path. Keep a separate row for omitted counts.
    final selected = ordered
        .take(
          math.min(
            _maximum_visible_categories,
            available ~/ _minimum_category_rows,
          ),
        )
        .toList();

    var represented = 0;
    for (final (index, category) in selected.indexed) {
      final budget =
          available ~/ selected.length +
          (index < available % selected.length ? 1 : 0);
      represented += _append_category(
        lines,
        category.key,
        category.value,
        budget,
      );
    }

    // A displayed ancestor accounts for all occurrences in its group, not
    // just one path row. Only unrepresented occurrences belong in overflow.
    final remaining = snapshot.count - represented;
    if (remaining > 0) {
      lines.add(
        TerminalLine(
          '… $remaining additional ${remaining == 1 ? 'entry' : 'entries'}',
          role: TerminalRole.muted,
        ),
      );
    }
    return List<TerminalLine>.unmodifiable(lines);
  }

  /// Appends a category within [budget] rows and returns its represented count.
  ///
  /// [lines] receives the prepared rows; [code] and [groups] describe a
  /// single error category. The category heading includes all occurrences.
  int _append_category(
    List<TerminalLine> lines,
    TargetInspectionErrorCode code,
    List<InspectionDiagnosticGroup> groups,
    int budget,
  ) {
    final start = lines.length;
    final total = _total(groups);
    lines.add(
      TerminalLine(
        '${_category_label(code, total)} ($total)',
        role: TerminalRole.warning,
      ),
    );

    final operations =
        <TargetInspectionOperation, List<InspectionDiagnosticGroup>>{};
    for (final group in groups) {
      operations.putIfAbsent(group.operation, () => []).add(group);
    }
    final ordered = operations.entries.toList()
      ..sort(
        (left, right) =>
            _operation_rank(left.key).compareTo(_operation_rank(right.key)),
      );
    final available = budget - 1;
    final selected = ordered
        .take(available ~/ _minimum_operation_rows)
        .toList();
    var represented = 0;
    InspectionDiagnostic? example;

    for (final (index, operation) in selected.indexed) {
      final operation_budget =
          available ~/ selected.length +
          (index < available % selected.length ? 1 : 0);
      final operation_total = _total(operation.value);
      final label = _operation_label(operation.key);
      final heading = code == TargetInspectionErrorCode.notFound && total > 1
          ? 'Missing entries (${label.toLowerCase()}: $operation_total)'
          : '$label ($operation_total)';

      // The operation total must never be attached to a particular path.
      // Each subsequent row has its own independently established count.
      lines.add(TerminalLine('  $heading:'));
      for (final group in operation.value.take(operation_budget - 1)) {
        final location = group.is_aggregate
            ? 'At/below ${group.path.value}'
            : group.path.value;
        lines.add(TerminalLine('    ${group.count}  $location'));
        represented += group.count;
        example ??= group.records.first;
      }
    }

    // The message belongs to a particular observed issue, not every failure
    // under the category. Show it as an example if space remains.
    if (example != null && lines.length - start < budget) {
      lines.add(
        TerminalLine(
          '  Example detail: ${example.issue.message}',
          role: TerminalRole.muted,
        ),
      );
    }
    return represented;
  }

  /// Returns the exact combined occurrence count of [groups].
  int _total(Iterable<InspectionDiagnosticGroup> groups) =>
      groups.fold<int>(0, (total, group) => total + group.count);

  /// Orders permission denials and missing entries before other categories.
  int _category_rank(TargetInspectionErrorCode code) => switch (code) {
    TargetInspectionErrorCode.permissionDenied => 0,
    TargetInspectionErrorCode.notFound => 1,
    _ => code.index + 2,
  };

  /// Prioritizes directory-related operations over entry inspections.
  int _operation_rank(TargetInspectionOperation operation) =>
      switch (operation) {
        TargetInspectionOperation.openTraversalDirectory => 0,
        TargetInspectionOperation.listDirectory => 1,
        TargetInspectionOperation.establishTraversalRoot => 2,
        _ => operation.index + 3,
      };

  /// Returns the heading for [code], using [count] for plural wording.
  String _category_label(TargetInspectionErrorCode code, int count) =>
      switch (code) {
        TargetInspectionErrorCode.permissionDenied => 'Permission denied',
        TargetInspectionErrorCode.notFound =>
          count == 1 ? 'Entry not found' : 'Entries not found',
        TargetInspectionErrorCode.notDirectory => 'Not a directory',
        TargetInspectionErrorCode.notSymbolicLink => 'Not a symbolic link',
        TargetInspectionErrorCode.invalidPath =>
          count == 1 ? 'Invalid path' : 'Invalid paths',
        TargetInspectionErrorCode.unsupportedFeature => 'Unsupported feature',
        TargetInspectionErrorCode.symbolicLinkLoop => 'Symbolic link loop',
        TargetInspectionErrorCode.targetUnavailable => 'Target unavailable',
        TargetInspectionErrorCode.ioFailure => 'Filesystem I/O failure',
        TargetInspectionErrorCode.identityUnavailable => 'Identity unavailable',
        TargetInspectionErrorCode.identityChanged => 'Identity changed',
        TargetInspectionErrorCode.filesystemBoundaryChanged =>
          'Filesystem boundary changed',
        TargetInspectionErrorCode.ambiguousPath => 'Ambiguous path',
        TargetInspectionErrorCode.unsupportedRootKind =>
          'Unsupported traversal root',
        TargetInspectionErrorCode.resourceBudgetExceeded =>
          'Resource budget exceeded',
        TargetInspectionErrorCode.resourceDisposalFailed =>
          'Resource disposal failed',
      };

  /// Explains the actual failed [operation] without inferring its cause.
  String _operation_label(
    TargetInspectionOperation operation,
  ) => switch (operation) {
    TargetInspectionOperation.capabilitiesFor =>
      'Could not discover capabilities',
    TargetInspectionOperation.inspect => 'Could not inspect',
    TargetInspectionOperation.listDirectory => 'Could not enumerate',
    TargetInspectionOperation.readSymbolicLink =>
      'Could not read symbolic link',
    TargetInspectionOperation.establishTraversalRoot =>
      'Could not establish traversal root',
    TargetInspectionOperation.verifyTraversal => 'Could not verify traversal',
    TargetInspectionOperation.openTraversalDirectory => 'Could not traverse',
    TargetInspectionOperation.disposeTraversalResource =>
      'Could not release traversal resource',
  };
}
