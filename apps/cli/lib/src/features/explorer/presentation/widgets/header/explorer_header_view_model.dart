import '../../../../../core/rendering/widgets/terminal_widget.dart';

import '../../../application/explorer_model.dart';

/// Immutable presentation state for the Explorer header.
///
/// ```dart
/// import 'package:rudra_cli/src/features/explorer/application/explorer_model.dart';
/// import 'package:rudra_cli/src/features/explorer/presentation/explorer_view_model.dart';
/// import 'package:rudra_cli/src/features/explorer/presentation/widgets/header/explorer_header.dart';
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
///   assert(ExplorerHeader(view_model.header).height == 3); // expected: true
/// }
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
