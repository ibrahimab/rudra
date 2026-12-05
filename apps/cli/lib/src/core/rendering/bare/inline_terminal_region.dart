import '../helpers/terminal_geometry.dart';
import '../theme.dart';
import '../widgets/terminal_widget.dart';

import 'bare_widget_renderer.dart';
import 'helpers/ansi_control.dart';
import 'helpers/ansi_text.dart';

/// Maintains a replaceable inline region in an ANSI-capable terminal.
///
/// The region occupies the tail of the caller's terminal output.
/// Its owner must prevent unrelated writes while the region is active.
///
/// One terminal column is reserved to reduce automatic wrapping.
/// One terminal row is reserved for the cursor below the frame.
///
/// Example geometry:
///
/// ```text
///       |<--------- terminal columns --------->|
///       +--------------------------------------+
///       | Existing command output             |
///       |--------------------------------------|
///       | Status: ACTIVE                      ||
///       | Regular files: 120                  ||
///       |--------------------------------------|
///       | #                                    |
///       +--------------------------------------+
///
///       |<------- usable frame width -------->|
///                                             ^
///                                      Reserved column
///
///       # = cursor on reserved row below frame
/// ```
///
/// Redraw sequence:
///
/// ```text
/// Existing frame        Cursor moved up       Replacement frame
///
/// Previous output       Previous output       Previous output
/// Status: ACTIVE        # Status: ACTIVE      Status: ACTIVE
/// Files: 120            Files: 120            Files: 185
/// #                                           #
///
///       -- move up two rows --> -- erase and replace rows -->
/// ```
///
/// Geometry changes can cause previous lines to reflow:
///
/// ```text
/// Before resize          After resize
///
/// Latest: /work/file     Latest: /work/
/// #                      file
///                        #
/// ```
///
/// The previous physical extent can no longer be trusted. The renderer
/// abandons the region instead of risking erasure of unrelated output.
///
/// Unchanged dimensions are not an absolute guarantee of unchanged
/// physical layout. Unicode width estimation and terminal-specific
/// behavior can still affect wrapping.
///
/// No alternate screen, raw input mode or cursor visibility changes
/// are required.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/bare/inline_terminal_region.dart';
/// import 'package:rudra_cli/src/core/rendering/helpers/terminal_geometry.dart';
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_label.dart';
///
/// void main() {
///   final output = StringBuffer();
///
///   final region = InlineTerminalRegion(
///     output: output,
///     geometry: () => TerminalGeometry(columns: 80, rows: 24),
///   ); // returns: InlineTerminalRegion
///
///   region.render(const TerminalLabel('Working...'));
///   region.render(const TerminalLabel('Still working...'));
///   region.clear();
/// }
/// ```
final class InlineTerminalRegion {
  /// Creates an inline region borrowing [output].
  ///
  /// [geometry] supplies current terminal dimensions. Null indicates
  /// that reliable geometry is unavailable.
  /// [theme] optionally replaces the default ANSI theme.
  ///
  /// The caller must establish ANSI support before construction.
  /// Construction performs no terminal writes.
  InlineTerminalRegion({
    required StringSink output,
    required TerminalGeometry? Function() geometry,
    TerminalTheme? theme,
  }) : _output = output,
       _geometry = geometry,
       _theme = theme ?? TerminalTheme.ansi;

  /// Rightmost columns excluded from widget layout.
  ///
  /// Reserving a column reduces terminal auto-wrap when rendered
  /// text reaches the physical display boundary.
  static const reserved_columns = 1;

  /// Rows reserved below the rendered frame for cursor positioning.
  ///
  /// The cursor must remain below the region so the next redraw can
  /// move upward by the exact number of owned rows.
  static const reserved_rows = 1;

  /// Borrowed terminal output destination.
  final StringSink _output;

  /// Current terminal geometry capability.
  final TerminalGeometry? Function() _geometry;

  /// Semantic styling used for widget rendering.
  final TerminalTheme _theme;

  /// Geometry under which the currently owned region was rendered.
  TerminalGeometry? _previous_geometry;

  /// Number of occupied rows immediately above the cursor.
  int _occupied_rows = 0;

  /// Whether reliable inline rendering has permanently been abandoned.
  bool _disabled = false;

  /// Whether the region has avoided permanent abandonment so far.
  ///
  /// A true result does not probe geometry. The next [render] can still fail
  /// to acquire a reliable region.
  bool get is_available => !_disabled;

  /// Renders [widget] within the replaceable inline region.
  ///
  /// Returns true after the frame is written. Returns false when geometry
  /// is unavailable, has changed since acquisition, or cannot hold the widget
  /// and cursor. With an owned frame, a changed widget height also abandons
  /// the region. Clear an owned frame before changing its height.
  ///
  /// Layout and encoding finish before any terminal output is written.
  /// An invalid declared or actual widget height can raise [StateError].
  /// A sink failure propagates and abandons cursor-relative ownership.
  bool render(TerminalWidget widget) {
    final geometry = _resolve_renderable_geometry(widget.height);

    if (geometry == null) {
      return false;
    }

    final lines = _render_widget_lines(widget, geometry);

    final frame = _compose_frame(lines);

    _write_frame(frame);

    // Retain physical ownership only after the complete write succeeds.
    _retain_region(geometry, widget.height);

    return true;
  }

  /// Clears the owned region and leaves the cursor at its original start.
  ///
  /// Abandons the region when previous geometry is no longer reliable.
  /// Repeated clearing without an owned region has no additional effect.
  void clear() {
    if (!_owns_region()) {
      return;
    }

    // A changed or unavailable geometry invalidates the previously
    // recorded row extent. Never erase rows based on stale dimensions.
    if (_has_geometry_changed(_geometry())) {
      _abandon();

      return;
    }

    final frame = _compose_clear_frame(_occupied_rows);

    // Release ownership before writing. If the write partially fails,
    // a later cleanup attempt must not erase the same presumed region.
    _release_region();

    _write_frame(frame);
  }

  /// Resolves dimensions suitable for rendering [widget_height] rows.
  ///
  /// Returns null after abandoning an unsuitable inline region.
  /// Throws [StateError] for a negative declared widget height.
  TerminalGeometry? _resolve_renderable_geometry(int widget_height) {
    if (_disabled) {
      return null;
    }

    if (widget_height < 0) {
      throw StateError('A widget cannot declare negative height.');
    }

    final geometry = _geometry();

    if (geometry == null) {
      _abandon();

      return null;
    }

    if (!_can_redraw_region(geometry, widget_height)) {
      _abandon();

      return null;
    }

    return geometry;
  }

  /// Determines whether [geometry] can safely accommodate the requested
  /// [widget_height] according to the renderer's conservative policy.
  ///
  /// This predicate performs no terminal writes or state mutations.
  bool _can_redraw_region(TerminalGeometry geometry, int widget_height) {
    return _can_fit_region(geometry, widget_height) &&
        !_has_geometry_changed(geometry) &&
        !_has_region_height_changed(widget_height);
  }

  /// Determines whether [geometry] has sufficient usable dimensions.
  ///
  /// [widget_height] is the number of requested frame rows.
  static bool _can_fit_region(TerminalGeometry geometry, int widget_height) {
    // At least one usable column must remain after reserving the
    // rightmost column to reduce automatic terminal wrapping.
    if (geometry.columns <= reserved_columns) {
      return false;
    }

    // Leave room beneath the frame for the cursor. Without this row,
    // the previously rendered region may scroll beyond its known extent.
    return widget_height <= geometry.rows - reserved_rows;
  }

  /// Determines whether [geometry] differs from the retained dimensions.
  ///
  /// No previous region means there is no previous layout to invalidate.
  bool _has_geometry_changed(TerminalGeometry? geometry) {
    final previous = _previous_geometry;

    return previous != null && previous != geometry;
  }

  /// Determines whether [widget_height] differs from an owned region.
  ///
  /// Changing its height would invalidate the existing redraw strategy.
  /// A differently sized region may be established after explicit clearing.
  bool _has_region_height_changed(int widget_height) {
    return _owns_region() && _occupied_rows != widget_height;
  }

  /// Determines whether any previously rendered rows remain owned.
  bool _owns_region() => _occupied_rows > 0;

  /// Builds sanitized and styled [widget] lines under [geometry].
  ///
  /// Reserves the rightmost display column before invoking the existing
  /// widget renderer.
  ///
  /// Returns encoded lines without their terminating newlines.
  List<String> _render_widget_lines(
    TerminalWidget widget,
    TerminalGeometry geometry,
  ) {
    final buffer = StringBuffer();

    BareWidgetRenderer(
      output: buffer,
      terminal_columns: () => geometry.columns - reserved_columns,
      theme: _theme,
      ansi_text: const AnsiText(enabled: true),
    ).render(widget);

    // The existing widget backend terminates every row with a newline.
    // Remove only the final empty split element, not genuine blank rows.
    return buffer.toString().split('\n')..removeLast();
  }

  /// Encodes a replacement frame containing [lines].
  ///
  /// Returns one buffered write containing only trusted control sequences
  /// and lines already encoded by the widget renderer.
  String _compose_frame(List<String> lines) {
    final frame = StringBuffer();

    if (_owns_region()) {
      // The cursor is immediately below the existing frame.
      // Return to the first owned row before replacing its content.
      frame.write(AnsiControl.carriage_return);
      frame.write(AnsiControl.move_cursor_up(_occupied_rows));
    }

    for (final line in lines) {
      // Reset the horizontal position and erase the entire existing
      // row so shorter replacement text cannot leave a stale suffix.
      frame.write(AnsiControl.carriage_return);
      frame.write(AnsiControl.clear_line);
      frame.writeln(line);
    }

    return frame.toString();
  }

  /// Encodes removal of exactly [rows] previously owned terminal rows.
  ///
  /// Leaves the cursor at the first erased row.
  static String _compose_clear_frame(int rows) {
    final frame = StringBuffer()
      ..write(AnsiControl.carriage_return)
      ..write(AnsiControl.move_cursor_up(rows));

    for (var index = 0; index < rows; index++) {
      frame.write(AnsiControl.carriage_return);
      frame.write(AnsiControl.clear_line);
      frame.writeln();
    }

    // Erasure moved the cursor below the former region. Return to
    // its original start so subsequent command output can reuse it.
    frame.write(AnsiControl.carriage_return);
    frame.write(AnsiControl.move_cursor_up(rows));

    return frame.toString();
  }

  /// Writes the encoded [frame] to the borrowed terminal destination.
  ///
  /// Abandons physical ownership if output fails. A partially written
  /// frame cannot establish a reliable cursor position.
  void _write_frame(String frame) {
    try {
      _output.write(frame);
    } catch (_) {
      _abandon();

      rethrow;
    }
  }

  /// Retains [geometry] and the number of successfully rendered [rows].
  void _retain_region(TerminalGeometry geometry, int rows) {
    _occupied_rows = rows;

    // An empty frame has no physical extent to retain or erase.
    _previous_geometry = rows == 0 ? null : geometry;
  }

  /// Releases recorded physical ownership without performing terminal I/O.
  void _release_region() {
    _occupied_rows = 0;
    _previous_geometry = null;
  }

  /// Permanently abandons redraw and releases uncertain physical ownership.
  ///
  /// Does not move the cursor or erase existing output.
  void _abandon() {
    _disabled = true;

    _release_region();
  }
}
