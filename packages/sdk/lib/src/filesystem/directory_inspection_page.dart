import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_target_contracts/rudra_target_observation.dart';

/// One ordered page of an admitted directory inspection. Feature mappers
/// can consume this contract directly when the SDK receives a validated page.
abstract interface class DirectoryInspectionPage {
  /// Identity shared by the pages of this inspection.
  String get inspection_id;

  /// One-based position in delivery order.
  int get sequence;

  /// Successfully inspected entries in this page.
  List<FilesystemEntry> get entries;

  /// Inspection failures in this page.
  List<InspectionIssue> get issues;

  /// Whether this page concluded the inspection.
  bool get is_terminal;
}
