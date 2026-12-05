import '../../../../../core/rendering/theme.dart';
import '../../../../../core/rendering/widgets/terminal_widget.dart';

import 'welcome_target_view_model.dart';

/// Displays configured target information or unsupported status.
///
/// This widget does not request an inspection or interpret
/// target-native paths.
///
/// An unsupported target is represented by an explicit warning.
///
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/theme.dart';
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
/// import 'package:rudra_cli/src/features/welcome/presentation/widgets/target/welcome_target.dart';
/// import 'package:rudra_cli/src/features/welcome/presentation/widgets/target/welcome_target_view_model.dart';
///
/// void main() {
///   final widget = WelcomeTarget(WelcomeTargetViewModel()); // returns: WelcomeTarget
///   assert(widget.height == WelcomeTarget.unsupported_rows); // expected: true
///   assert(
///     widget.build(TerminalConstraints()).first.role == TerminalRole.warning,
///   ); // expected: true
/// }
/// ```
final class WelcomeTarget implements TerminalWidget {
  /// Creates a target presentation component.
  const WelcomeTarget(this.view_model);

  /// Target-specific presentation data.
  final WelcomeTargetViewModel view_model;

  /// Rows used when a target is configured.
  static const int configured_rows = 3;

  /// Rows used when no target is available.
  static const int unsupported_rows = 2;

  /// Three display rows for a configured target or two for the
  /// unsupported-target message. Both include the trailing blank row.
  @override
  int get height => view_model.can_inspect ? configured_rows : unsupported_rows;

  /// Renders the selected target within [constraints].
  ///
  /// Returns terminal lines describing the current target view.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    if (view_model.can_inspect) {
      yield TerminalLine('Target: ${view_model.target_id}');

      yield TerminalLine(
        'Starting directory: ${view_model.starting_directory}',
        role: TerminalRole.path,
      );
    } else {
      yield const TerminalLine(
        'Filesystem inspection is not available '
        'for the current target.',
        role: TerminalRole.warning,
      );
    }

    yield const TerminalLine('');
  }
}
