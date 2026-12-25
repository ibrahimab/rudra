import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:uuid/uuid.dart';

import '../client/client_connection.dart';
import 'directory_inspection_page.dart';
import 'directory_listing.dart';
import 'inspection_issue.dart';
import 'messaging/list/filesystem_list_messages.dart';

/// Provides host-backed read-only filesystem inspection.
///
/// Filesystem operations execute through the SDK's shared authenticated
/// connection against one configured filesystem target.
///
/// Bounded observation batches are assembled into immutable directory
/// listings independently of frontend presentation.
///
/// Run with a reachable Rudra host and a frontend identity permitted to
/// connect. The example directory must exist on the host’s target.
///
/// Example:
/// ```dart
/// final sdk = RudraSdk();
/// await sdk.connect();
/// try {
///   final listing = await sdk.filesystem.list(
///     directory: TargetPath('/workspace'),
///   ); // returns: DirectoryListing
///
///   print(listing.entries.length); // prints: the number of immediate entries observed
///   print(listing.is_complete); // prints: whether the directory inspection completed
/// } finally {
///   await sdk.close();
/// }
/// ```
final class FilesystemService {
  /// Borrows [connection] and optional [events] for validated pages and the
  /// assembled listing returned to the caller.
  ///
  /// The owning SDK establishes and disposes the connection.
  /// Construction performs no application operations.
  FilesystemService({
    required ClientConnection connection,
    EventPublishers? events,
  }) : _connection = connection,
       _pages = events?.publisher<DirectoryInspectionPage>(),
       _listings = events?.publisher<DirectoryListing>(),
       _entries = events?.publisher<FilesystemEntry>(),
       _issues = events?.publisher<InspectionIssue>();

  final EventPublisher<DirectoryInspectionPage>? _pages;
  final EventPublisher<DirectoryListing>? _listings;
  final EventPublisher<FilesystemEntry>? _entries;
  final EventPublisher<InspectionIssue>? _issues;

  /// Borrowed authenticated application request capability.
  final ClientConnection _connection;

  /// Lists and inspects the immediate children of [directory].
  ///
  /// The directory must use absolute target-native path syntax.
  ///
  /// Returns an immutable directory listing containing successful
  /// entries, typed inspection issues and authoritative completion
  /// status. The inspection admission supplies the host's target identifier.
  ///
  /// All requests belonging to the inspection remain bound to
  /// the same authenticated communication session.
  ///
  /// Throws [StateError] when connectivity is unavailable, replaced,
  /// or the host returns inconsistent inspection metadata.
  ///
  /// Communication and remote execution failures propagate.
  /// Failed transfers are explicitly retired where possible.
  ///
  /// The complete listing is accumulated in memory before returning.
  /// Filesystem observations are not atomic snapshots.
  Future<DirectoryListing> list({required TargetPath directory}) async {
    final session = _connection.require_session();

    final inspection_id = Uuid().v4();

    final entries = <FilesystemEntry>[];
    final issues = <InspectionIssue>[];

    try {
      final accepted = await _connection.request(
        FilesystemListOpenRequest(
          inspection_id: inspection_id,
          directory: directory,
        ),
        session: session,
      );

      if (accepted.inspection_id != inspection_id) {
        throw StateError('Filesystem inspection admission mismatch.');
      }

      var sequence = 1;

      while (true) {
        final batch = await _connection.request(
          FilesystemListNextRequest(
            inspection_id: inspection_id,
            sequence: sequence,
          ),
          session: session,
        );

        // Validate the logical inspection and batch position
        // before accepting any returned observations.
        if (batch.inspection_id != inspection_id ||
            batch.sequence != sequence) {
          throw StateError('Filesystem observation batch mismatch.');
        }

        entries.addAll(batch.entries);
        issues.addAll(batch.issues);

        final is_complete = batch.status == FilesystemListBatchStatus.complete;
        if (is_complete && issues.isNotEmpty) {
          throw StateError('Filesystem inspection completion mismatch.');
        }
        _pages?.publish(batch);
        final successes = _entries;
        if (successes != null && successes.has_subscribers) {
          for (final entry in batch.entries) {
            successes.publish(entry);
          }
        }
        final failures = _issues;
        if (failures != null && failures.has_subscribers) {
          for (final issue in batch.issues) {
            failures.publish(issue);
          }
        }
        if (batch.status.is_terminal) {
          final listing = DirectoryListing(
            target_id: accepted.target_id,
            directory: directory,
            entries: entries,
            issues: issues,
            is_complete: is_complete,
          );
          _listings?.publish(listing);
          return listing;
        }

        sequence++;
      }
    } catch (_) {
      // Admission may have succeeded even when its response
      // was lost. Retire the original inspection identifier
      // without submitting another inspection operation.
      try {
        final cancelled = await _connection.request(
          FilesystemListCancelRequest(inspection_id: inspection_id),
          session: session,
        );

        if (cancelled.inspection_id != inspection_id) {
          throw StateError('Filesystem inspection cancellation mismatch.');
        }
      } catch (_) {
        // When retirement cannot be confirmed, terminate the
        // original session rather than leave an abandoned
        // inspection attached to an otherwise usable session.
        try {
          await session.close();
        } catch (_) {
          // Preserve the original application failure.
          // Connection ownership retains disposal verification.
        }
      }

      rethrow;
    }
  }
}
