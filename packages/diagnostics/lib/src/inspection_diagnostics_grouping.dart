import 'package:rudra_target_contracts/rudra_target_contracts.dart';

import 'inspection_diagnostic.dart';
import 'inspection_diagnostics_snapshot.dart';

/// Derived group of inspection failures at one lexical location.
///
/// A group retains the exact records it represents. A shared ancestor does
/// not establish that inspection of that ancestor itself failed.
///
/// `groups` is a nonempty result of [InspectionDiagnosticsGrouping.group].
///
/// Example:
/// ```dart
/// final group = groups.first;
/// assert(group.count == group.direct_count + group.descendant_count);
/// ```
final class InspectionDiagnosticGroup {
  /// Captures [records] at [path], with [direct_count] occurrences at the path.
  InspectionDiagnosticGroup._({
    required this.path,
    required Iterable<InspectionDiagnostic> records,
    required this.direct_count,
  }) : records = List<InspectionDiagnostic>.unmodifiable(records);

  /// Exact affected path or shared lexical ancestor.
  final TargetPath path;

  /// Immutable underlying records represented by this group only.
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

  /// Failed observations at the displayed lexical location itself.
  final int direct_count;

  /// Failed observations strictly beneath the displayed location.
  int get descendant_count => count - direct_count;

  /// Whether this group represents multiple distinct diagnostic records.
  bool get is_aggregate => records.length > 1;
}

/// Selects informative, nonoverlapping diagnostic groups within a budget.
///
/// A prefix forest preserves category and operation boundaries. Greedy
/// refinement compares the best visible groups before and after splitting a
/// branch. Each distinct record contributes 1 / (1 + distance) to the
/// location utility, where distance is the number of hidden path components.
/// Repeated occurrences affect counts but do not add location utility.
/// The result is deterministic, not necessarily globally optimal.
///
/// `snapshot` in the example is an established diagnostic snapshot.
///
/// Example:
/// ```dart
/// final groups = const InspectionDiagnosticsGrouping().group(
///   snapshot,
///   path_semantics: const PosixTargetPathSemantics(),
///   max_groups: 4,
/// );
/// assert(groups.length <= 4);
/// ```
final class InspectionDiagnosticsGrouping {
  /// Creates a stateless grouping capability without filesystem I/O.
  const InspectionDiagnosticsGrouping();

  /// Selects up to [max_groups] groups from [snapshot].
  ///
  /// [path_semantics] interprets the requested base and lexical hierarchy.
  /// Optional [code] and [operation] restrict the eligible records, allowing
  /// a presenter to allocate a budget to each operation independently.
  /// A zero budget returns no groups. Negative budgets and invalid base
  /// syntax throw [ArgumentError]. Invalid or out-of-scope affected paths
  /// remain exact candidates and never participate in ancestor aggregation.
  ///
  /// Returns immutable groups ordered by category, operation, descending
  /// occurrence count and exact path spelling. Groups never share records.
  /// The requested base is never a derived aggregate. If every eligible
  /// record fits, all exact paths are returned without aggregation.
  List<InspectionDiagnosticGroup> group(
    InspectionDiagnosticsSnapshot snapshot, {
    required TargetPathSemantics path_semantics,
    required int max_groups,
    TargetInspectionErrorCode? code,
    TargetInspectionOperation? operation,
  }) {
    if (max_groups < 0) {
      throw ArgumentError.value(max_groups, 'max_groups', 'Negative budget.');
    }
    final base = snapshot.base;
    path_semantics.components(base);

    if (max_groups == 0) {
      return const [];
    }

    final records = snapshot.records.where((record) {
      return (code == null || record.issue.code == code) &&
          (operation == null || record.issue.operation == operation);
    }).toList()..sort(_compare_records);
    if (records.length <= max_groups) {
      return _capture(records.map(_Candidate.exact));
    }

    final roots =
        <
          (TargetInspectionErrorCode, TargetInspectionOperation),
          _DiagnosticNode
        >{};
    final frontier = <_Candidate>[];

    for (final record in records) {
      final issue = record.issue;
      final relative = _relative_components(base, issue.path, path_semantics);

      // The base itself and paths without an established lexical relationship
      // remain independent exact candidates, even when other paths are grouped.
      if (relative == null || relative.isEmpty) {
        frontier.add(_Candidate.exact(record));
        continue;
      }
      final root = roots.putIfAbsent((
        issue.code,
        issue.operation,
      ), () => _DiagnosticNode(base));
      root.add(record, relative, path_semantics);
    }

    for (final root in roots.values) {
      frontier.addAll(root.children.values.map(_Candidate.subtree));
    }
    return _capture(_refine(frontier, max_groups));
  }

  /// Returns scope-relative components, or null for unsupported paths.
  List<String>? _relative_components(
    TargetPath base,
    TargetPath path,
    TargetPathSemantics semantics,
  ) {
    try {
      return semantics.relative_components(base, path);
    } on ArgumentError {
      return null;
    }
  }

  /// Refines the disjoint [frontier] within [budget] visible groups.
  ///
  /// Omitted frontier candidates remain eligible during refinement. A split
  /// is accepted only if its best visible combination improves the current
  /// score. Each accepted split replaces an ancestor with strict descendants
  /// and any direct records, so the search necessarily terminates.
  List<_Candidate> _refine(List<_Candidate> frontier, int budget) {
    while (true) {
      frontier.sort(_compare_candidates);
      final visible = frontier.take(budget).toList();
      var best = _SelectionScore(visible);
      _Candidate? split;

      for (final candidate in frontier) {
        final replacement = candidate.refinement;
        if (replacement.isEmpty) {
          continue;
        }

        // Only the best unchanged budget-sized prefix can enter a proposed
        // selection. Everything ranked below it is dominated by that prefix.
        final proposed = <_Candidate>[
          ...frontier.where((item) => !identical(item, candidate)).take(budget),
          ...replacement,
        ]..sort(_compare_candidates);
        final score = _SelectionScore(proposed.take(budget));

        if (score.compare_to(best) > 0) {
          best = score;
          split = candidate;
        }
      }

      if (split == null) {
        return visible;
      }
      frontier.remove(split);
      frontier.addAll(split.refinement);
    }
  }

  /// Materializes selected [candidates] only, in presentation order.
  List<InspectionDiagnosticGroup> _capture(Iterable<_Candidate> candidates) {
    final groups = candidates.map((candidate) => candidate.capture()).toList()
      ..sort(_compare_groups);
    return List<InspectionDiagnosticGroup>.unmodifiable(groups);
  }
}

/// Mutable, operation-local prefix node used only during group selection.
final class _DiagnosticNode {
  /// Creates an empty node at the supplied lexical [path].
  _DiagnosticNode(this.path);

  /// Lexical location established through target path semantics.
  final TargetPath path;

  /// Immediate descendants indexed by complete path component.
  final Map<String, _DiagnosticNode> children = {};

  /// Records located at this node, not its descendants.
  final List<InspectionDiagnostic> direct = [];

  /// Exact combined occurrence count of this subtree.
  int count = 0;

  /// Number of distinct records in this subtree.
  int locations = 0;

  /// Sum of discounted location contributions to this subtree.
  double utility = 0;

  /// Inserts [record] at [relative] using [semantics].
  ///
  /// Each visited node accumulates a contribution discounted by the number
  /// of remaining path components. The synthetic root is never a candidate.
  void add(
    InspectionDiagnostic record,
    List<String> relative,
    TargetPathSemantics semantics,
  ) {
    var node = this;
    for (var index = 0; index < relative.length; index++) {
      final component = relative[index];
      final parent = node;
      node = parent.children.putIfAbsent(
        component,
        () => _DiagnosticNode(semantics.child(parent.path, component)),
      );
      node.count += record.count;
      node.locations++;
      node.utility += 1 / (relative.length - index);
    }
    node.direct.add(record);
  }

  /// Returns the exact records represented by this subtree.
  ///
  /// Use an explicit stack so deep paths do not consume the Dart call stack.
  Iterable<InspectionDiagnostic> records() sync* {
    final pending = [this];
    while (pending.isNotEmpty) {
      final node = pending.removeLast();
      yield* node.direct;
      pending.addAll(node.children.values);
    }
  }
}

/// One exact record or a disjoint subtree eligible for a presentation row.
final class _Candidate {
  /// Creates a candidate retaining one exact [record].
  _Candidate.exact(InspectionDiagnostic record)
    : _record = record,
      _node = null;

  /// Creates a candidate representing all records within [node].
  _Candidate._aggregate(_DiagnosticNode node) : _node = node, _record = null;

  /// Collapses unary chains that have no direct failure evidence.
  ///
  /// Moving down such a chain preserves every represented record and
  /// improves specificity without consuming another row.
  factory _Candidate.subtree(_DiagnosticNode node) {
    var current = node;
    while (current.direct.isEmpty && current.children.length == 1) {
      current = current.children.values.single;
    }
    if (current.locations == 1) {
      return _Candidate.exact(current.direct.single);
    }
    return _Candidate._aggregate(current);
  }

  /// Exact record when this candidate represents one affected path.
  final InspectionDiagnostic? _record;

  /// Selected subtree when this candidate represents multiple records.
  final _DiagnosticNode? _node;

  /// Displayed location with its original spelling for exact records.
  TargetPath get path => _record?.issue.path ?? _node!.path;

  /// One representative record used only to establish category and operation.
  late final InspectionDiagnostic representative =
      _record ?? _node!.records().first;

  /// Exact number of represented failure occurrences.
  int get count => _record?.count ?? _node!.count;

  /// Number of represented distinct diagnostic records.
  int get locations => _record == null ? _node!.locations : 1;

  /// Number of represented records at the displayed location itself.
  int get exact_locations => _record == null ? _node!.direct.length : 1;

  /// Discounted location utility independent of repeated occurrences.
  double get utility => _record == null ? _node!.utility : 1.0;

  /// Disjoint alternatives that replace this aggregate, if any.
  ///
  /// Cache the alternatives for repeated greedy evaluations of a frontier.
  late final List<_Candidate> refinement = _refine_subtree();

  /// Returns the direct records and child subtrees of this candidate.
  List<_Candidate> _refine_subtree() {
    final node = _node;
    if (node == null) {
      return const [];
    }
    return [
      ...node.direct.map(_Candidate.exact),
      ...node.children.values.map(_Candidate.subtree),
    ];
  }

  /// Materializes the selected records and exact direct occurrence count.
  InspectionDiagnosticGroup capture() {
    final record = _record;
    if (record != null) {
      return InspectionDiagnosticGroup._(
        path: record.issue.path,
        records: [record],
        direct_count: record.count,
      );
    }
    final node = _node!;
    return InspectionDiagnosticGroup._(
      path: node.path,
      records: node.records().toList()..sort(_compare_records),
      direct_count: node.direct.fold<int>(
        0,
        (total, item) => total + item.count,
      ),
    );
  }
}

/// Additive score for a proposed visible selection of disjoint candidates.
final class _SelectionScore {
  /// Accumulates the additive score of disjoint [candidates].
  _SelectionScore(Iterable<_Candidate> candidates) {
    for (final candidate in candidates) {
      utility += candidate.utility;
      locations += candidate.locations;
      exact_locations += candidate.exact_locations;
      count += candidate.count;
    }
  }

  /// Discounted location information represented by the selection.
  double utility = 0;

  /// Number of distinct represented diagnostic records.
  int locations = 0;

  /// Number of those records represented at their exact lexical location.
  int exact_locations = 0;

  /// Exact occurrence count represented by the selection.
  int count = 0;

  /// Compares [other] lexicographically by utility, coverage, exactness and
  /// occurrence count. Tied plans preserve the existing deterministic frontier.
  int compare_to(_SelectionScore other) {
    final utility_order = utility.compareTo(other.utility);
    if (utility_order != 0) {
      return utility_order;
    }
    final location_order = locations.compareTo(other.locations);
    if (location_order != 0) {
      return location_order;
    }
    final exact_order = exact_locations.compareTo(other.exact_locations);
    if (exact_order != 0) {
      return exact_order;
    }
    return count.compareTo(other.count);
  }
}

/// Orders records deterministically before accumulating floating-point utility.
int _compare_records(InspectionDiagnostic left, InspectionDiagnostic right) {
  final category = left.issue.code.index.compareTo(right.issue.code.index);
  if (category != 0) {
    return category;
  }
  final operation = left.issue.operation.index.compareTo(
    right.issue.operation.index,
  );
  if (operation != 0) {
    return operation;
  }
  return left.issue.path.value.compareTo(right.issue.path.value);
}

/// Orders candidates by descending utility, coverage, exactness and count.
/// Ties use category, operation and displayed path spelling.
int _compare_candidates(_Candidate left, _Candidate right) {
  final utility = right.utility.compareTo(left.utility);
  if (utility != 0) {
    return utility;
  }
  final locations = right.locations.compareTo(left.locations);
  if (locations != 0) {
    return locations;
  }
  final exact = right.exact_locations.compareTo(left.exact_locations);
  if (exact != 0) {
    return exact;
  }
  final count = right.count.compareTo(left.count);
  if (count != 0) {
    return count;
  }
  final category = left.representative.issue.code.index.compareTo(
    right.representative.issue.code.index,
  );
  if (category != 0) {
    return category;
  }
  final operation = left.representative.issue.operation.index.compareTo(
    right.representative.issue.operation.index,
  );
  if (operation != 0) {
    return operation;
  }
  return left.path.value.compareTo(right.path.value);
}

/// Orders selected groups for display, independently of selection priority.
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
