import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/bare/bare_widget_renderer.dart';
import '../../../core/rendering/bare/helpers/ansi_text.dart';
import '../../../core/rendering/helpers/byte_size_formatter.dart';
import '../../../core/rendering/helpers/terminal_text.dart';
import '../../../core/rendering/theme.dart';
import '../../../core/rendering/widgets/terminal_column.dart';
import '../../../core/rendering/widgets/terminal_label.dart';

import '../../explorer/terminal/explorer_terminal_host.dart';
import '../../explorer/terminal/terminal_input.dart';
import '../../explorer/terminal/terminal_key.dart';

import 'scan_report_output.dart';
import 'scan_result_selection.dart';

/// Runs one terminal selection and optional pruning confirmation.
///
/// The terminal owns input and restoration. The SDK owns review authority and
/// execution. Long paths wrap into review pages, all of which must be shown
/// before confirmation is accepted. A confirmed operation ends the interaction
/// so its durable result can be written to the normal terminal transcript.
///
/// Example:
/// ```dart
/// // terminal is a fresh interactive terminal host. sdk is connected.
/// final interaction = ScanInteraction(terminal: terminal, pruning: sdk.pruning);
/// final result = await interaction.run(report); // returns: PruneExecution?
/// ```
final class ScanInteraction {
  /// Borrows the invocation's [terminal] and connected [pruning] service.
  const ScanInteraction({required this.terminal, required this.pruning});

  /// Terminal modes, dimensions, raw keys and output owner.
  final ExplorerTerminalHost terminal;

  /// Reusable connected pruning capability.
  final PruneService pruning;

  /// Whether review controls fit without clipping.
  bool get is_usable =>
      terminal.is_interactive &&
      terminal.terminal_columns >= 42 &&
      terminal.terminal_rows >= 8;

  /// Runs one interaction against [report], returning null on quit or EOF.
  ///
  /// Terminal and connection failures propagate after restoration. An
  /// unconfirmed review is cancelled before returning when it is still known.
  Future<PruneExecution?> run(ScanReport report) =>
      terminal.run_interactive(() => _Interaction(this, report).run());
}

/// Invocation-local input and presentation lifecycle.
final class _Interaction {
  /// Captures the immutable scan report and initial cursor state.
  _Interaction(this.interaction, this.report)
    : _selection = ScanResultSelection(
        count: report.largest_files.files.length,
      ),
      _renderer = BareWidgetRenderer(
        output: interaction.terminal.output,
        terminal_columns: () => interaction.terminal.terminal_columns - 1,
        theme: TerminalTheme.ansi,
        ansi_text: const AnsiText(enabled: true),
        redraw_screen: true,
      );

  /// Borrowed invocation dependencies.
  final ScanInteraction interaction;

  /// Historical scan findings, kept intact throughout the interaction.
  final ScanReport report;

  /// Shared widget renderer operating within the owned alternate screen.
  final BareWidgetRenderer _renderer;

  /// Current immutable cursor and marked rows.
  ScanResultSelection _selection;

  /// Authoritative review currently presented, if any.
  PruneReview? _review;

  /// Operation identity retained if a confirmation result becomes unavailable.
  String? _confirming;

  /// Current review page, starting from zero.
  int _page = 0;

  /// Furthest sequential page successfully presented at current dimensions.
  int _seen_page = -1;

  /// Page index of the last available review page after wrapping.
  int _last_page = 0;

  /// Geometry associated with the pages already presented.
  (int, int)? _review_layout;

  /// Current input or execution feedback.
  String? _message;

  /// Outstanding SDK interaction, if any. Concurrent input is discarded.
  Future<void>? _pending;

  /// Stops input admission on quit, interruption or a terminal result.
  final _stopped = Completer<void>();

  /// First interaction failure and its original stack.
  (Object, StackTrace)? _error;

  /// Durable result returned to the normal screen.
  PruneExecution? _result;

  /// Consumes physical key events within terminal ownership, then drains work.
  Future<PruneExecution?> run() async {
    _render();
    final keys = TerminalInput(source: interaction.terminal.input_bytes)
        .read_keys()
        .listen(_on_key, onError: _stop, onDone: _stop);
    try {
      await _stopped.future;
      await _pending;
      if (_error case (final error, final stack)) {
        if (_confirming case final id?) {
          Error.throwWithStackTrace(_PruneResultUnavailable(id, error), stack);
        }
        Error.throwWithStackTrace(error, stack);
      }
      return _result;
    } finally {
      await keys.cancel();
      if (_review case final review?)
        await interaction.pruning.cancel(review.id);
    }
  }

  /// Ends the input loop, retaining the first asynchronous failure.
  void _stop([Object? error, StackTrace? stack]) {
    if (error != null) _error ??= (error, stack ?? StackTrace.current);
    if (!_stopped.isCompleted) _stopped.complete();
  }

  /// Handles one decoded key while a new action can be admitted.
  void _on_key(TerminalKey key) {
    if (_stopped.isCompleted) return;
    final character = key is TerminalCharacterKey
        ? key.character.toLowerCase()
        : null;
    if (character == 'q' || key == TerminalSpecialKey.interrupt) {
      _stop();
      return;
    }
    if (_pending != null) return;

    try {
      if (_review case final review?) {
        _review_key(review, key, character);
      } else {
        _ranking_key(key, character);
      }
      if (!_stopped.isCompleted && _pending == null) _render();
    } catch (error, stack) {
      _stop(error, stack);
    }
  }

  /// Changes selection or opens the authoritative review of the complete set.
  void _ranking_key(TerminalKey key, String? character) {
    _message = null;
    if (key == TerminalSpecialKey.up) _selection = _selection.move(-1);
    if (key == TerminalSpecialKey.down) _selection = _selection.move(1);
    if (character == ' ') _selection = _selection.toggle();
    if (character != 'p') return;
    if (_selection.selected.isEmpty) {
      _message = 'Select one or more files first.';
      return;
    }
    _pending = _settle(() async {
      _review = await interaction.pruning.review(
        _selection.to_prune_selection(report),
      );
      _review_layout = null;
    });
  }

  /// Navigates review pages, cancels, or explicitly confirms an eligible set.
  void _review_key(PruneReview review, TerminalKey key, String? character) {
    if (key == TerminalSpecialKey.up) _page = (_page - 1).clamp(0, _last_page);
    if (key == TerminalSpecialKey.down)
      _page = (_page + 1).clamp(0, _last_page);
    if (character == 'n') {
      _pending = _settle(() async {
        await interaction.pruning.cancel(review.id);
        _review = null;
      });
    }
    // A resize invalidates page acknowledgement under the previous wrapping.
    if (character == 'y' &&
        review.can_confirm &&
        _seen_page == _last_page &&
        _page == _last_page &&
        _review_layout == _dimensions) {
      _confirming = review.id;
      _review = null;
      _pending = _settle(() async {
        _result = await interaction.pruning.confirm(review.id);
        _confirming = null;
        _stop();
      });
    }
  }

  /// Settles an SDK operation without accepting buffered action keys.
  Future<void> _settle(Future<void> Function() operation) async {
    try {
      try {
        await operation();
      } on PruneRequestException catch (error) {
        _message = error.toString();
        _confirming = null;
      }
      if (!_stopped.isCompleted) _render();
    } catch (error, stack) {
      _stop(error, stack);
    } finally {
      _pending = null;
    }
  }

  /// Reads a consistent layout for the next screen.
  (int, int) get _dimensions => (
    interaction.terminal.terminal_columns,
    interaction.terminal.terminal_rows,
  );

  /// Renders a bounded ranking or exact-path review using shared widgets.
  void _render() {
    if (!interaction.is_usable)
      throw StateError('Terminal is too small for scan review.');
    final (columns, rows) = _dimensions;
    if (_review case final review?) {
      _render_review(review, rows, columns);
    } else {
      _render_ranking(rows);
    }
  }

  /// Draws only the ranking window surrounding the focused entry.
  void _render_ranking(int rows) {
    final files = report.largest_files.files;
    final visible = rows - 6;
    final first = (_selection.cursor - visible + 1).clamp(0, files.length);
    _renderer.render(
      TerminalColumn(
        children: [
          const TerminalLabel(
            'Largest files at scan time',
            role: TerminalRole.title,
          ),
          TerminalLabel(
            'Traversal ${report.coverage.is_complete ? 'complete' : 'incomplete'}'
            ' • Analysis ${report.largest_files.is_complete ? 'complete' : 'incomplete'}',
          ),
          if (files.isEmpty) const TerminalLabel('No eligible observed files.'),
          for (final (offset, file) in files.skip(first).take(visible).indexed)
            TerminalLabel(
              '${first + offset == _selection.cursor ? '>' : ' '} '
              '[${_selection.selected.contains(first + offset) ? 'x' : ' '}] '
              '${first + offset + 1}. ${file.path.value.split('/').last}',
              role: first + offset == _selection.cursor
                  ? TerminalRole.selected
                  : TerminalRole.text,
            ),
          if (files.isNotEmpty)
            TerminalLabel(
              'Logical ${ByteSizeFormatter.format(files[_selection.cursor].logical_size_bytes)}',
            ),
          if (files.isNotEmpty)
            TerminalLabel(
              'Allocated ${ByteSizeFormatter.format(files[_selection.cursor].allocated_size_bytes)}',
            ),
          if (_message case final message?)
            TerminalLabel(message, role: TerminalRole.warning),
          const TerminalLabel(
            '↑↓ Move  Space Select  P Review  Q Quit',
            role: TerminalRole.muted,
          ),
        ],
      ),
    );
  }

  /// Wraps exact paths and evidence, then presents one complete review page.
  void _render_review(PruneReview review, int rows, int columns) {
    if (_review_layout != (columns, rows)) {
      _review_layout = (columns, rows);
      _page = 0;
      _seen_page = -1;
    }
    final lines = <String>[
      for (final (index, file) in review.selection.files.indexed) ...[
        '${index + 1}. ${TerminalText.quote_path(file.path.value)}',
        'Logical ${file.metadata.logical_size_bytes ?? 'unknown'} B   '
            'Allocated ${file.metadata.allocated_size_bytes ?? 'unknown'} B',
        if (review.checks[index].issue case final issue?) ...[
          prune_issue_label(issue),
          if (review.checks[index].current != null)
            prune_check_label(review.checks[index]),
        ],
      ],
    ].expand((line) => _wrap(line, columns - 1)).toList();

    final page_size = rows - 4;
    _last_page = (lines.length - 1) ~/ page_size;
    final reviewed = _seen_page >= _last_page - 1 && _page == _last_page;
    _renderer.render(
      TerminalColumn(
        children: [
          const TerminalLabel(
            'Review permanent removal',
            role: TerminalRole.title,
          ),
          TerminalLabel(
            '${review.selection.files.length} file(s) • Page ${_page + 1}/${_last_page + 1}',
          ),
          for (final line in lines.skip(_page * page_size).take(page_size))
            TerminalLabel(line),
          TerminalLabel(
            review.can_confirm && reviewed
                ? 'Y Permanently remove  N Back  Q Quit'
                : '↑↓ Review pages  N Back  Q Quit',
            role: TerminalRole.warning,
          ),
        ],
      ),
    );
    if (_page == _seen_page + 1) _seen_page = _page;
  }

  /// Wraps an escaped line without clipping any reviewed character.
  Iterable<String> _wrap(String line, int width) sync* {
    // All path characters are ASCII-escaped before wrapping.
    final safe = TerminalText.sanitize(line);
    for (var start = 0; start < safe.length; start += width) {
      yield safe.substring(start, (start + width).clamp(0, safe.length));
    }
  }
}

/// Preserves execution identity when the terminal cannot obtain an outcome.
final class _PruneResultUnavailable implements Exception {
  /// Retains the [id] whose outcome can be read from the authoritative journal.
  const _PruneResultUnavailable(this.id, this.cause);

  /// Confirmed review identity submitted to the host.
  final String id;

  /// Communication or execution failure that prevented acknowledgement.
  final Object cause;

  /// Reports uncertainty without guessing a filesystem outcome.
  @override
  String toString() => 'Pruning outcome unavailable for $id. $cause';
}
