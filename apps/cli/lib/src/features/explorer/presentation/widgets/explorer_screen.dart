import '../../../../core/rendering/widgets/terminal_column.dart';
import '../../../../core/rendering/widgets/terminal_widget.dart';

import '../explorer_view_model.dart';

import 'directory/explorer_directory.dart';
import 'footer/explorer_footer.dart';
import 'header/explorer_header.dart';

/// Composes the complete Explorer terminal screen.
///
/// The screen delegates each presentation responsibility to
/// an independent, reusable widget.
///
/// It uses the shared [TerminalColumn] layout contract rather
/// than manually writing screen lines.
///
/// The layout consists of:
/// - [ExplorerHeader].
/// - [ExplorerDirectory].
/// - [ExplorerFooter].
///
/// The widget tree's height is the sum of its children.
///
/// [fixed_rows] derives from the component height contracts,
/// so the Explorer runner does not need to know the layout.
///
/// The additional terminal safety row belongs to the runner,
/// not to this widget.
///
/// No SDK access, navigation, persistence, or terminal I/O
/// occurs during construction or building.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/explorer/application/explorer_model.dart';
/// import 'package:rudra_cli/src/features/explorer/presentation/explorer_view_model.dart';
/// import 'package:rudra_cli/src/features/explorer/presentation/widgets/explorer_screen.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   final listing = DirectoryListing(
///     target_id: 'fixture',
///     directory: TargetPath('/workspace'),
///     entries: [],
///     is_complete: true,
///   ); // returns: DirectoryListing
///   final explorer_model = ExplorerModel(
///     root_directory: listing.directory,
///     listing: listing,
///   ); // returns: ExplorerModel
///
///   final view_model = ExplorerViewModel.from_navigation(
///     explorer: explorer_model,
///     contributions: [],
///     visible_row_limit: 12,
///   ); // returns: ExplorerViewModel
///
///   final screen = ExplorerScreen(view_model); // returns: ExplorerScreen
///
///   final reserved_rows = ExplorerScreen.fixed_rows; // returns: 7
///   final total_rows = screen.height; // returns: 19
/// }
/// ```
final class ExplorerScreen implements TerminalWidget {
  /// Composes the independently prepared component view models.
  ExplorerScreen(ExplorerViewModel view_model)
    : _layout = TerminalColumn(
        children: [
          ExplorerHeader(view_model.header),
          ExplorerDirectory(view_model.directory),
          ExplorerFooter(view_model.footer),
        ],
      );

  /// Root vertical layout containing the screen components.
  final TerminalColumn _layout;

  /// Fixed-height rows excluding the directory entry viewport.
  ///
  /// This value comes from the widgets that actually render
  /// the screen, rather than from independent runner constants.
  static int get fixed_rows =>
      ExplorerHeader.fixed_rows +
      ExplorerDirectory.heading_rows +
      ExplorerFooter.fixed_rows;

  /// Total frame rows including the fixed chrome and the directory viewport.
  @override
  int get height => _layout.height;

  /// Composes the Explorer screen under [constraints].
  ///
  /// Returns terminal lines from the screen's child widgets.
  @override
  Iterable<TerminalLine> build(TerminalConstraints constraints) {
    return _layout.build(constraints);
  }
}
