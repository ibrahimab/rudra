import '../../../../../core/rendering/widgets/terminal_widget.dart';

import '../../../application/explorer_model.dart';

/// Immutable presentation state for the Explorer header.
///
/// Example:
/// ```dart
/// final directory = TargetPath('/workspace');
/// final explorer_model = ExplorerModel(
///   root_directory: directory,
///   listing: DirectoryListing(
///     target_id: 'local',
///     directory: directory,
///     entries: [],
///     is_complete: true,
///   ),
/// );
/// final view_model = ExplorerHeaderViewModel(
///   explorer: explorer_model,
///   statuses: [const TerminalLine('Workflow active')],
/// );
/// assert(view_model.statuses.single.text == 'Workflow active');
/// ```
final class ExplorerHeaderViewModel {
  /// Creates the header presentation snapshot.
  ///
  /// [explorer] supplies the displayed directory. [statuses] supplies the
  /// contributed status text in display order and is copied on construction.
  ExplorerHeaderViewModel({
    required this.explorer,
    Iterable<TerminalLine> statuses = const [],
  }) : statuses = List<TerminalLine>.unmodifiable(statuses);

  /// Navigation snapshot associated with the displayed header.
  final ExplorerModel explorer;

  /// Contributed text for the header's single status row.
  final List<TerminalLine> statuses;
}
