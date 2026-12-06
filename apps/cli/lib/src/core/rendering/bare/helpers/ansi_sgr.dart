/// ANSI Select Graphic Rendition values shared by terminal renderers.
///
/// The ANSI text formatter combines a foreground code with the prefix and final
/// m, then resets the style so it cannot affect the following line.
///
/// Provide a complete ANSI SGR sequence, including the terminating `m`.
///
/// Example:
/// ```dart
/// final styled = AnsiSgr.apply('Ready', '${AnsiSgr.prefix}${AnsiSgr.bold}m');
/// assert(styled == '\x1b[1mReady\x1b[0m');
/// ```
abstract final class AnsiSgr {
  /// Starts a control sequence.
  static const prefix = '\x1b[';

  /// Restores terminal defaults.
  static const reset = 0;

  /// Enables increased intensity.
  static const bold = 1;

  /// Enables decreased intensity.
  static const dim = 2;

  /// Reverses foreground and background colors.
  static const reverse = 7;

  /// Selects the red foreground.
  static const red = 31;

  /// Selects the green foreground.
  static const green = 32;

  /// Selects the yellow foreground.
  static const yellow = 33;

  /// Selects the blue foreground.
  static const blue = 34;

  /// Selects the magenta foreground.
  static const magenta = 35;

  /// Selects the cyan foreground.
  static const cyan = 36;

  /// Selects the bright-black foreground.
  static const gray = 90;

  /// Styles already safe [value] with [sequence] and restores terminal defaults.
  static String apply(String value, String sequence) =>
      '$sequence$value${prefix}${reset}m';
}
