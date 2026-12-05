import '../../../../core/rendering/widgets/terminal_column.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

import '../about_view_model.dart';
import 'information/about_information.dart';

/// Composes the complete About terminal screen.
///
/// The screen owns no application information directly.
/// It delegates to independently modeled presentation widgets.
///
/// Layout uses the shared [TerminalColumn] contract,
/// consistent with Explorer and Welcome.
///
/// Its height is derived from the child widgets rather than
/// maintained independently.
///
/// Construction and building perform no filesystem, SDK,
/// or terminal I/O.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/about/presentation/about_presenter.dart';
/// import 'package:rudra_cli/src/features/about/presentation/widgets/about_screen.dart';
///
/// void main() {
///   final about_view_model = const AboutPresenter().present(
///     product_name: 'Rudra',
///   ); // returns: AboutViewModel
///
///   final screen = AboutScreen(about_view_model); // returns: AboutScreen
///
///   print(screen.height); // prints: 1
/// }
/// ```
final class AboutScreen implements TerminalWidget {
  /// Builds the current About screen composition.
  AboutScreen(AboutViewModel view_model)
    : _layout = TerminalColumn(
        children: [AboutInformation(view_model.information)],
      );

  /// Root vertical composition of About widgets.
  final TerminalColumn _layout;

  /// Display rows reported by the assembled information widget.
  @override
  int get height => _layout.height;

  /// Composes the About screen using the supplied [constraints].
  ///
  /// Returns terminal lines from the screen's presentation widgets.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) {
    return _layout.build(constraints);
  }
}
