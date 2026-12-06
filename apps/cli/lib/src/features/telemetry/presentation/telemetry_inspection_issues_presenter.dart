import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_widget.dart';

import 'telemetry_view_model.dart';

/// Converts structured inspection diagnostics into bounded presentation.
///
/// Error categories determine headings, while failed inspection
/// operations determine explanations.
///
/// Permission-denied directory operations are prioritized over
/// individual entry inspection failures. Retained samples are never
/// interpreted as permission-dialog boundaries.
///
/// Example:
/// ```dart
/// final source = TelemetrySource();
/// try {
///   final execution = source.begin(); // returns: ExecutionTelemetry
///   execution.consume(FilesystemObservation.failure(InspectionIssue(
///     code: TargetInspectionErrorCode.permissionDenied,
///     operation: TargetInspectionOperation.openTraversalDirectory,
///     path: TargetPath('/workspace/private'),
///     message: 'Permission denied.',
///   )));
///   execution.finish(ExecutionTelemetryStatus.completed);
///   final snapshot = source.current.execution!;
///   final lines = const TelemetryInspectionIssuesPresenter().present(snapshot);
///   // returns: List<TerminalLine>
///   assert(lines[1].text == 'Permission denied (1)');
///   assert(lines[2].text.trim() == 'Could not traverse: /workspace/private');
/// } finally {
///   await source.close();
/// }
/// ```
final class TelemetryInspectionIssuesPresenter {
  /// Creates a stateless diagnostic presenter.
  const TelemetryInspectionIssuesPresenter();

  /// Maximum number of error categories shown simultaneously.
  ///
  /// Remaining categories remain represented in the omitted
  /// observation count.
  static const _maximum_visible_categories = 2;

  /// Reserves one heading row and one potential overflow row.
  static const _reserved_rows = 2;

  /// Available rows for categorized diagnostic content.
  static const _content_rows =
      TelemetryViewModel.inspection_diagnostic_rows - _reserved_rows;

  /// Presents diagnostic measurements from [snapshot].
  ///
  /// Returns immutable presentation lines within the configured
  /// diagnostic height. Counts remain exact even when only a subset
  /// of representative paths can be displayed.
  List<TerminalLine> present(ExecutionTelemetrySnapshot snapshot) {
    final lines = <TerminalLine>[
      const TerminalLine(
        'INSPECTION ISSUE BREAKDOWN',
        role: TerminalRole.heading,
      ),
    ];

    if (snapshot.inspection_issues == 0) {
      lines.add(
        const TerminalLine(
          'No inspection issues observed.',
          role: TerminalRole.muted,
        ),
      );

      return List<TerminalLine>.unmodifiable(lines);
    }

    final categories = _group_categories(snapshot.inspection_issue_groups);

    final visible_categories = categories.entries.toList()
      ..sort(
        (left, right) =>
            _category_rank(left.key).compareTo(_category_rank(right.key)),
      );

    final selected = visible_categories
        .take(_maximum_visible_categories)
        .toList();

    // Divide the available rows between visible categories so that
    // one category cannot consume the complete diagnostic region.
    final row_budget = _content_rows ~/ selected.length;

    var displayed_samples = 0;

    for (final category in selected) {
      displayed_samples += _append_category(
        lines,
        code: category.key,
        groups: category.value,
        row_budget: row_budget,
      );
    }

    // Samples represent individual failed observations, not necessarily
    // distinct filesystem objects across the complete execution.
    final remaining = snapshot.inspection_issues - displayed_samples;

    if (remaining > 0) {
      lines.add(
        TerminalLine(
          '… $remaining additional '
          '${remaining == 1 ? 'entry' : 'entries'}',
          role: TerminalRole.muted,
        ),
      );
    }

    return List<TerminalLine>.unmodifiable(lines);
  }

  /// Groups operation-specific [groups] by their error category.
  ///
  /// Creates a presentation-local collection without modifying
  /// authoritative diagnostic measurements.
  Map<TargetInspectionErrorCode, List<TelemetryInspectionIssueGroup>>
  _group_categories(Iterable<TelemetryInspectionIssueGroup> groups) {
    final categories =
        <TargetInspectionErrorCode, List<TelemetryInspectionIssueGroup>>{};

    for (final group in groups) {
      categories.putIfAbsent(group.code, () => []).add(group);
    }

    return categories;
  }

  /// Appends one diagnostic category to [lines].
  ///
  /// [code] determines its heading.
  /// [groups] supplies exact operation counts and representative samples.
  /// [row_budget] includes the category heading.
  ///
  /// Returns the number of representative issue samples displayed.
  ///
  /// Operation summaries receive priority over additional paths.
  /// A native diagnostic message is shown when capacity remains.
  int _append_category(
    List<TerminalLine> lines, {
    required TargetInspectionErrorCode code,
    required List<TelemetryInspectionIssueGroup> groups,
    required int row_budget,
  }) {
    final start = lines.length;

    final total = groups.fold<int>(0, (count, group) => count + group.count);

    lines.add(
      TerminalLine(
        '${_category_label(code, total)} ($total)',
        role: TerminalRole.warning,
      ),
    );

    final ordered_groups = List<TelemetryInspectionIssueGroup>.of(groups)
      ..sort(
        (left, right) =>
            _operation_rank(left.operation)
                .compareTo(_operation_rank(right.operation)),
      );

    bool has_room() => lines.length - start < row_budget;

    final displayed_groups = <TelemetryInspectionIssueGroup>[];

    var displayed_samples = 0;

    // Show one representative issue for each operation before spending
    // remaining rows on additional paths from an individual operation.
    for (final group in ordered_groups) {
      if (!has_room()) {
        break;
      }

      final sample = group.samples.first;

      lines.add(
        TerminalLine('  ${_group_label(group, total)}: ${sample.path.value}'),
      );

      displayed_groups.add(group);
      displayed_samples++;
    }

    // Additional retained paths supplement the operation summaries.
    // The first sample has already been displayed above.
    for (final group in displayed_groups) {
      for (final sample in group.samples.skip(1)) {
        if (!has_room()) {
          break;
        }

        lines.add(TerminalLine('    ${sample.path.value}'));

        displayed_samples++;
      }
    }

    // Preserve the actual native diagnostic message when space permits.
    // Do not fabricate a reason or attribute it to a permission dialog.
    if (has_room() && displayed_groups.isNotEmpty) {
      final sample = displayed_groups.first.samples.first;

      lines.add(
        TerminalLine('  Detail: ${sample.message}', role: TerminalRole.muted),
      );
    }

    return displayed_samples;
  }

  /// Returns the operation explanation for [group].
  ///
  /// [category_total] determines singular or plural category wording.
  /// Operation counts are shown when multiple failures occurred.
  String _group_label(TelemetryInspectionIssueGroup group, int category_total) {
    final operation = _operation_label(group.operation);

    if (group.code == TargetInspectionErrorCode.notFound &&
        category_total > 1) {
      return 'Missing entries '
          '(${operation.toLowerCase()}: ${group.count})';
    }

    if (category_total == 1) {
      return operation;
    }

    return '$operation (${group.count})';
  }

  /// Returns the presentation priority of an error [code].
  ///
  /// Permission failures and missing entries receive priority.
  /// Remaining categories retain their declared enum order.
  int _category_rank(TargetInspectionErrorCode code) {
    return switch (code) {
      TargetInspectionErrorCode.permissionDenied => 0,
      TargetInspectionErrorCode.notFound => 1,
      _ => code.index + 2,
    };
  }

  /// Returns the presentation priority of an inspection [operation].
  ///
  /// Directory-related failures appear before individual entry
  /// failures because they can explain inaccessible branches.
  int _operation_rank(TargetInspectionOperation operation) {
    return switch (operation) {
      TargetInspectionOperation.openTraversalDirectory => 0,
      TargetInspectionOperation.listDirectory => 1,
      TargetInspectionOperation.establishTraversalRoot => 2,
      _ => operation.index + 3,
    };
  }

  /// Returns a human-readable heading for [code].
  ///
  /// [count] selects singular or plural wording where applicable.
  String _category_label(TargetInspectionErrorCode code, int count) {
    return switch (code) {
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
  }

  /// Returns an explanation of the failed inspection [operation].
  ///
  /// Wording describes the operation that could not be completed,
  /// without inferring unobserved filesystem contents.
  String _operation_label(TargetInspectionOperation operation) {
    return switch (operation) {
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
}
