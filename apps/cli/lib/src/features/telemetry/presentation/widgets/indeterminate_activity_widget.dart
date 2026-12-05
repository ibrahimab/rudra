import 'dart:math';

import '../../../../core/rendering/theme.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

/// Displays an indeterminate activity indicator.
///
/// A fixed-size segment moves back and forth along a bounded track.
/// Its position represents animation phase, never completion percentage.
///
/// Animation geometry:
///
/// ```text
/// Frame A — phase 6, right boundary
///
///        |<--------- track_width: 8 --------->|
///        [ -   -   -   -   -   -   =   = ]
///          0   1   2   3   4   5   6   7
///        |<-------- offset: 6 ------>|<-->|
///                                  segment: 2
///
///        trailing: 0
///
/// Frame B — phase 7, moving left
///
///                                <---
///        [ -   -   -   -   -   =   =   - ]
///          0   1   2   3   4   5   6   7
///        |<----- offset: 5 ----->|<-->|<->
///                              segment  trailing
///                                 2         1
///
/// Variable          Frame A    Frame B
/// ------------------------------------
/// phase                   6          7
/// track_width             8          8
/// segment_width           2          2
/// travel                  6          6
/// cycle_length           12         12
/// position                6          7
/// offset                  6          5
/// trailing                0          1
/// ```
///
/// The brackets occupy two additional display columns.
/// Position increases as animation advances, but offset decreases after
/// the right boundary. This reflection produces the return movement.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
/// import 'package:rudra_cli/src/features/telemetry/presentation/widgets/indeterminate_activity_widget.dart';
///
/// void main() {
///   final widget = IndeterminateActivityWidget(phase: 7);
///   // returns: IndeterminateActivityWidget
///
///   final constraints = TerminalConstraints(columns: 10); // returns: TerminalConstraints
///
///   final line = widget.build(constraints).single; // returns: TerminalLine
///
///   assert(line.text == '[-----==-]'); // expected: true
/// }
/// ```
///
/// With 10 display columns the 8-column track contains a 2-column segment.
/// The offset follows a 12-tick cycle, including the return trip.
///
/// ```text
/// phase       0         1         6         7        12
/// offset      0         1         6         5         0
/// line       [==------] [-==-----] [------==] [-----==-] [==------]
/// ```
final class IndeterminateActivityWidget implements TerminalWidget {
  /// Creates an activity indicator for animation [phase].
  ///
  /// Throws [ArgumentError] when the phase is negative.
  IndeterminateActivityWidget({required this.phase}) {
    if (phase < 0) {
      throw ArgumentError.value(
        phase,
        'phase',
        'Animation phase cannot be negative.',
      );
    }
  }

  /// Maximum track width independent of available terminal size.
  static const maximum_track_width = 32;

  /// Display columns occupied by the surrounding brackets.
  static const boundary_width = 2;

  /// Divisor used to determine the moving segment's width.
  ///
  /// A value of four gives a segment approximately one quarter
  /// of the track's width.
  static const segment_divisor = 4;

  /// Nonnegative frontend-owned animation step index.
  ///
  /// Each increment advances the segment by one column unless
  /// the track is completely occupied by the segment.
  ///
  /// The segment reverses direction at either boundary.
  /// This value does not represent time or execution progress.
  final int phase;

  /// Exact number of rows occupied by the activity indicator.
  @override
  int get height => 1;

  /// Builds the indicator within [constraints].
  ///
  /// Returns exactly one line, including when insufficient width
  /// prevents an indicator from being displayed.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    // Unbounded layout still uses the configured maximum track width.
    // The indicator must not grow indefinitely with terminal size.
    final columns = constraints.columns ?? maximum_track_width + boundary_width;

    // Reserve columns for the surrounding brackets and constrain the
    // remaining track to its supported maximum width.
    final track_width = min(
      maximum_track_width,
      max(0, columns - boundary_width),
    );

    // Without a usable track, preserve the widget's one-row height
    // contract while emitting no indicator content.
    if (track_width == 0) {
      yield const TerminalLine('');

      return;
    }

    // Use approximately one quarter of the track for the moving
    // segment, but never let a narrow track produce an empty segment.
    final segment_width = max(1, track_width ~/ segment_divisor);

    // The segment can move only through the space not occupied by
    // its own width. This is its maximum possible horizontal offset.
    final travel = track_width - segment_width;

    final offset = _calculate_offset(phase, travel);

    // Fill the remaining space after the moving segment so every
    // frame retains exactly the same track width.
    final trailing = track_width - segment_width - offset;

    yield TerminalLine(
      '[${'-' * offset}${'=' * segment_width}${'-' * trailing}]',
      role: TerminalRole.path,
    );
  }

  /// Calculates the horizontal segment offset for [phase].
  ///
  /// [travel] represents the maximum number of columns the segment
  /// can move before reaching the opposite boundary.
  ///
  /// Returns an offset between zero and [travel], inclusive.
  /// Performs no state mutations or terminal operations.
  static int _calculate_offset(int phase, int travel) {
    // A segment occupying the complete track cannot move.
    // This also avoids modulo by a zero-length cycle.
    if (travel == 0) {
      return 0;
    }

    // A complete cycle travels to the opposite boundary and then
    // returns through the same positions to the initial boundary.
    final cycle_length = travel * 2;

    // Map an arbitrary animation step into its repeating cycle.
    final position = phase % cycle_length;

    // During the first half, offset and position increase together.
    // Reflect the second half so the segment travels back instead
    // of jumping directly to the beginning of the track.
    return position <= travel ? position : cycle_length - position;
  }
}
