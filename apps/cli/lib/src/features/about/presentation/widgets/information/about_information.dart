import '../../../../../core/rendering/theme.dart';
import '../../../../../core/rendering/widgets/terminal_widget.dart';

import 'about_information_view_model.dart';

/// Displays Rudra's application identity and description.
///
/// The widget receives only its dedicated presentation model.
///
/// It produces one terminal line without directly writing
/// to stdout or managing terminal capabilities.
///
/// Sanitization, optional styling, and width handling belong
/// to the shared rendering backend.
///
/// The widget never invokes SDK services or filesystem operations.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/about/presentation/widgets/information/about_information.dart';
/// import 'package:rudra_cli/src/features/about/presentation/widgets/information/about_information_view_model.dart';
///
/// void main() {
///   final widget = AboutInformation(
///     AboutInformationViewModel(
///       product_name: 'Rudra',
///       description: 'User-directed filesystem exploration.',
///     ),
///   ); // returns: AboutInformation
///
///   print(widget.height); // prints: 1
/// }
/// ```
final class AboutInformation implements TerminalWidget {
  /// Creates a presentation widget from prepared application data.
  const AboutInformation(this.view_model);

  /// Information displayed by this widget.
  final AboutInformationViewModel view_model;

  /// Number of rows occupied by the information component.
  static const int fixed_rows = 1;

  /// Display rows reserved for the product label and description.
  @override
  int get height => fixed_rows;

  /// Renders About information using the available [constraints].
  ///
  /// Returns the informational terminal lines in display order.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) sync* {
    yield TerminalLine(
      '${view_model.product_name} - ${view_model.description}',
      role: TerminalRole.title,
    );
  }
}
