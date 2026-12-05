import '../../../application/explorer_model.dart';

/// Immutable presentation state for Explorer's keyboard instructions.
///
/// ```dart
/// import 'package:rudra_cli/src/features/explorer/application/explorer_model.dart';
/// import 'package:rudra_cli/src/features/explorer/presentation/widgets/actions/explorer_actions_view_model.dart';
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
///   final model = ExplorerActionsViewModel(
///     explorer: explorer_model,
///     instructions: ['S starts'],
///   ); // returns: ExplorerActionsViewModel
///   assert(model.instructions.single == 'S starts'); // expected: true
/// }
/// ```
final class ExplorerActionsViewModel {
  /// Creates a keyboard-instruction snapshot.
  ///
  /// [explorer] supplies the current closed state. [instructions] supplies
  /// contributed shortcut hints in display order and is copied on construction.
  ExplorerActionsViewModel({
    required this.explorer,
    Iterable<String> instructions = const [],
  }) : instructions = List<String>.unmodifiable(instructions);

  /// Navigation state associated with the rendered instructions.
  final ExplorerModel explorer;

  /// Visible feature shortcut hints for the current application snapshot.
  final List<String> instructions;
}
