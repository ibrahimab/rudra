import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_validation/rudra_validation.dart';

import 'inspection_diagnostic.dart';

/// Immutable diagnostic facts captured for one execution.
///
/// The snapshot retains exact affected paths and occurrence counts.
/// It does not infer inaccessible descendants or permission boundaries.
///
/// Finalization establishes that no further diagnostic observations
/// belong to this execution. It does not establish traversal success.
///
/// Example:
/// ```dart
/// final snapshot = InspectionDiagnosticsSnapshot(
///   execution_id: 1,
///   base: TargetPath('/workspace'),
///   is_final: false,
///   records: const [],
/// );
///
/// assert(snapshot.count == 0);
/// assert(!snapshot.is_final);
/// ```
final class InspectionDiagnosticsSnapshot {
  /// Creates a validated immutable diagnostic snapshot.
  ///
  /// [execution_id] correlates this snapshot with its owning execution.
  /// [base] is the requested traversal base used for lexical grouping.
  /// [is_final] establishes whether diagnostic consumption has ended.
  /// [omitted] counts occurrences beyond the distinct-location budget.
  /// [records] supplies unique diagnostic aggregates.
  ///
  /// The record collection is defensively copied.
  ///
  /// Throws [ValidationException] for invalid execution identity,
  /// duplicate diagnostic identities or aggregate count overflow.
  InspectionDiagnosticsSnapshot({
    required this.execution_id,
    required this.base,
    required this.is_final,
    required Iterable<InspectionDiagnostic> records,
    this.omitted = 0,
  }) : records = List<InspectionDiagnostic>.unmodifiable(records) {
    _snapshot_validation.require_valid(this);
  }

  /// Positive execution correlation identifier supplied by composition.
  ///
  /// This is not a durable scan identity or authorization credential.
  final int execution_id;

  /// Requested target-native traversal base.
  ///
  /// Grouping algorithms interpret this path using the target's
  /// lexical path semantics.
  final TargetPath base;

  /// Whether this execution has finished consuming diagnostics.
  final bool is_final;

  /// Immutable aggregates for every distinct diagnostic identity.
  final List<InspectionDiagnostic> records;

  /// Number of failed inspections outside the retained location sample.
  final int omitted;

  /// Full occurrence count, including locations outside the sample.
  int get total_issues => count + omitted;

  /// Number of unsuccessful inspection observations in the retained sample.
  ///
  /// Construction validates that this sum is representable.
  late final int count = records.fold<int>(
    0,
    (total, record) => total + record.count,
  );
}

/// Mandatory feature-owned diagnostic snapshot validation.
final _snapshot_validation = ValidatorRegistry<InspectionDiagnosticsSnapshot>([
  const _ExecutionIdentityValidator(),
  const _DiagnosticRecordsValidator(),
]);

/// Validates the execution correlation identity independently of records.
final class _ExecutionIdentityValidator
    implements Validator<InspectionDiagnosticsSnapshot> {
  const _ExecutionIdentityValidator();

  @override
  Iterable<ValidationIssue> validate(
    InspectionDiagnosticsSnapshot value,
  ) sync* {
    if (value.execution_id <= 0) {
      yield const ValidationIssue(
        code: 'diagnostics.invalid_execution_id',
        field: 'execution_id',
        message: 'Execution identity must be positive.',
      );
    }
  }
}

/// Validates diagnostic record uniqueness and aggregate arithmetic.
final class _DiagnosticRecordsValidator
    implements Validator<InspectionDiagnosticsSnapshot> {
  const _DiagnosticRecordsValidator();

  @override
  Iterable<ValidationIssue> validate(
    InspectionDiagnosticsSnapshot value,
  ) sync* {
    final identities =
        <(TargetInspectionErrorCode, TargetInspectionOperation, String)>{};

    if (value.omitted < 0) {
      yield const ValidationIssue(
        code: 'diagnostics.negative_omitted',
        field: 'omitted',
        message: 'Omitted occurrences must be nonnegative.',
      );
    }
    var total = value.omitted;
    var overflowed = false;

    for (final record in value.records) {
      final issue = record.issue;

      final identity = (issue.code, issue.operation, issue.path.value);

      if (!identities.add(identity)) {
        yield const ValidationIssue(
          code: 'diagnostics.duplicate_record',
          field: 'records',
          message: 'Diagnostic identities must be unique.',
        );
      }

      // Continue checking record identities even after arithmetic
      // overflow makes the combined count unavailable.
      if (overflowed) {
        continue;
      }

      final next = total + record.count;

      if (next < total) {
        overflowed = true;

        yield const ValidationIssue(
          code: 'diagnostics.count_overflow',
          field: 'records',
          message: 'Combined diagnostic count is not representable.',
        );
      } else {
        total = next;
      }
    }
  }
}
