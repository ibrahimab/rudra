import '../../../../../core/rendering/theme.dart';
import '../../../../../core/rendering/widgets/terminal_widget.dart';

import 'welcome_footer_view_model.dart';

/// Presents Welcome's informational filesystem safety statement.
///
/// The footer performs no authorization, filesystem operations,
/// or terminal I/O.
///
/// ```dart
/// import 'package:rudra_cli/src/core/rendering/widgets/terminal_widget.dart';
/// import 'package:rudra_cli/src/features/welcome/presentation/widgets/footer/welcome_footer.dart';
/// import 'package:rudra_cli/src/features/welcome/presentation/widgets/footer/welcome_footer_view_model.dart';
///
/// void main() {
///   final widget = WelcomeFooter(
///     WelcomeFooterViewModel(safety_statement: 'Exploration is read-only.'),
///   ); // returns: WelcomeFooter
///   assert(
///     widget
///         .build(TerminalConstraints())
///         .any((line) => line.text.contains('read-only')),
///   ); // expected: true
/// }
/// ```
final class WelcomeFooter implements TerminalWidget {
  /// Creates a safety footer from its own presentation model.
  const WelcomeFooter(this.view_model);

  /// Footer-specific presentation data.
  final WelcomeFooterViewModel view_model;

  /// Spacer and safety statement.
  static const int fixed_rows = 2;

  /// Display rows reserved for the welcome safety statement.
  @override
  int get height => fixed_rows;

  /// Renders the Welcome footer within [constraints].
  ///
  /// Returns the footer's terminal lines in presentation order.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    yield const TerminalLine('');

    yield TerminalLine(view_model.safety_statement, role: TerminalRole.muted);
  }
}
