import 'package:args/command_runner.dart';

import '../application/dev_tasks.dart';

/// Short aliases for Rudra workspace packages.
///
/// Full package names remain supported without registration.
const Map<String, String> _package_aliases = {
  'cli': 'rudra_cli',
  'sdk': 'rudra_sdk',
  'sqlite': 'rudra_persistence_sqlite',
  'contracts': 'rudra_target_contracts',
  'macos': 'rudra_target_inspection',
  'scope': 'rudra_scope',
  'tree_shaking': 'rudra_tree_shaking',
  'traversal': 'rudra_traversal',
  'platform_macos': 'rudra_platform_macos',
};

/// Resolves a verification target to its workspace package name.
///
/// The `all` target selects the complete workspace.
/// Unknown names pass through for authoritative workspace
/// validation by [DevTasks].
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/dev_tools/cli/verify_command.dart';
///
/// void main() {
///   assert(resolve_verify_target('sqlite') == 'rudra_persistence_sqlite'); // expected: true
/// }
/// ```
String? resolve_verify_target(String target) {
  if (target == 'all') {
    return null;
  }

  return _package_aliases[target] ?? target;
}

/// Formats and verifies a selected Rudra workspace target.
///
/// This development-only command delegates execution to
/// [DevTasks] and never performs filesystem cleanup.
///
/// Example
///
/// From a Rudra checkout, run ./rudra verify sdk to format the SDK and then
/// execute the quality gate for that package.
final class VerifyCommand extends Command<int> {
  /// Canonical CLI name used by the command contribution.
  static const command_name = 'verify';

  /// Creates a verification command backed by development tasks.
  VerifyCommand(this._tasks);

  /// Repository development operations.
  final DevTasks _tasks;

  /// Canonical subcommand name used for dispatch and help.
  @override
  String get name => command_name;

  /// Help text for the combined formatting and quality gate.
  @override
  String get description =>
      'Format and verify all packages or a selected workspace package.';

  /// Usage spelling including the optional workspace package selector.
  @override
  String get invocation => 'rudra verify [all|package]';

  /// Resolves the target and executes the verification pipeline.
  ///
  /// Defaults to the complete workspace when no target is given.
  /// Invalid argument counts produce a usage error.
  @override
  Future<int> run() {
    final arguments = argResults!.rest;

    if (arguments.length > 1) {
      throw UsageException('Expected at most one verification target.', usage);
    }

    final target = arguments.isEmpty ? 'all' : arguments.single;

    if (target.trim().isEmpty) {
      throw UsageException('Verification target must not be empty.', usage);
    }

    return _tasks.verify(package_name: resolve_verify_target(target));
  }
}
