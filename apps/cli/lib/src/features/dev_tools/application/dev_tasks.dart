import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';

import 'package:rudra_cli/rudra_cli.dart';

/// Identifies a package belonging to the Rudra Dart workspace.
///
/// The package name is used for CLI filtering, while the path identifies
/// its location relative to the workspace root.
///
/// This object contains discovery metadata only. It does not indicate
/// that a package supports a particular target or has runnable tests.
///
/// ```dart
/// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
///
/// void main() {
///   final packages = parse_workspace_packages(
///     'Package  Path\nrudra_cli  apps/cli/\n',
///   ); // returns: List<WorkspacePackage>
///   assert(packages.single.path == 'apps/cli/'); // expected: true
/// }
/// ```
final class WorkspacePackage {
  /// Creates an immutable workspace package description.
  const WorkspacePackage({required this.name, required this.path});

  /// Package name declared by its pubspec.
  final String name;

  /// Directory path relative to the workspace root.
  final String path;
}

/// Parses the output of `dart pub workspace list`.
///
/// Expected output starts with `Package` and `Path` column headers,
/// followed by one row per workspace member.
///
/// The function fails explicitly when the output cannot be parsed,
/// rather than silently omitting packages.
///
/// Throws [FormatException] for invalid headers, malformed entries,
/// or listings containing no packages.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
///
/// void main() {
///   final packages = parse_workspace_packages(
///     'Package     Path\n'
///     'rudra_cli   apps/cli/\n',
///   ); // returns: List<WorkspacePackage>
///
///   assert(packages.first.name == 'rudra_cli'); // expected: true
///   assert(packages.first.path == 'apps/cli/'); // expected: true
/// }
/// ```
List<WorkspacePackage> parse_workspace_packages(String output) {
  final lines = output.split(RegExp(r'\r?\n'));

  if (!RegExp(r'^Package\s+Path$').hasMatch(lines.first.trim())) {
    throw const FormatException('Unexpected workspace listing header.');
  }

  final packages = <WorkspacePackage>[];

  for (final line in lines.skip(1)) {
    if (line.trim().isEmpty) {
      continue;
    }

    // Package names contain no whitespace, and the CLI separates
    // table columns with at least two whitespace characters.
    final match = RegExp(r'^\s*(\S+)\s{2,}(.+?)\s*$').firstMatch(line);

    if (match == null) {
      throw FormatException('Invalid workspace package entry: $line');
    }

    packages.add(
      WorkspacePackage(name: match.group(1)!, path: match.group(2)!.trim()),
    );
  }

  if (packages.isEmpty) {
    throw const FormatException('No workspace packages discovered.');
  }

  return List<WorkspacePackage>.unmodifiable(packages);
}

/// Extracts workspace paths from Dart's package listing.
///
/// Preserved for compatibility with the existing parser tests.
/// New functionality should use [parse_workspace_packages], which
/// retains both the package name and directory path.
List<String> parse_workspace_paths(String output) {
  return parse_workspace_packages(output)
      .map((package) => package.path)
      .toList(growable: false);
}

/// Constructs the arguments passed to Dart's package test runner.
///
/// Each supplied filter is forwarded without rewriting its meaning.
/// This allows Dart's test framework to handle regular expressions
/// and tag selector expressions using its documented semantics.
///
/// Null filters are omitted entirely.
///
/// Example:
/// ```dart
/// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
///
/// void main() {
///   final arguments = build_test_arguments(
///     test_name: 'TargetDescriptor',
///     exclude_tags: 'slow',
///   ); // returns: List<String>
///
///   assert(arguments.first == 'test'); // expected: true
/// }
/// ```
List<String> build_test_arguments({
  String? test_name,
  String? tags,
  String? exclude_tags,
}) {
  final arguments = <String>['test'];

  if (test_name != null) {
    arguments.addAll(['--name', test_name]);
  }

  if (tags != null) {
    arguments.addAll(['--tags', tags]);
  }

  if (exclude_tags != null) {
    arguments.addAll(['--exclude-tags', exclude_tags]);
  }

  return arguments;
}

/// Provides development operations for the Rudra monorepo.
///
/// Every task executes relative to [repo_root], except package tests,
/// which execute within their respective workspace package.
///
/// Commands run sequentially and stop on failure. A failed command
/// never reports overall success.
///
/// The development composition owns this service. Construction retains
/// the checkout and metadata provider without discovering workspace resources.
///
/// ```dart
/// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
///
/// void main() {
///   final packages = parse_workspace_packages(
///     'Package  Path\nrudra_sdk  packages/sdk/\n',
///   ); // returns: List<WorkspacePackage>
///   assert(packages.single.name == 'rudra_sdk'); // expected: true
/// }
/// ```
final class DevTasks {
  /// Creates an inactive development task service for the repository.
  ///
  /// [command_contributions] supplies the composed command tree at verification
  /// time, after registration has completed.
  /// [output] receives progress and summaries and defaults to [stdout].
  /// [error_output] receives diagnostics and defaults to [stderr].
  /// Dart subprocesses inherit the terminal when both destinations are the
  /// standard streams. With custom destinations, their text is forwarded to the
  /// corresponding sinks and their input is closed.
  DevTasks(
    this.repo_root, {
    required this.command_contributions,
    StringSink? output,
    StringSink? error_output,
  }) : _output = output ?? stdout,
       _error_output = error_output ?? stderr;

  final StringSink _output;
  final StringSink _error_output;

  /// Absolute or relative directory containing the workspace pubspec.
  final Directory repo_root;

  /// Exit status of a bundle whose command surface could not be verified.
  static const _verification_failed = 1;

  /// Supplies command metadata before availability filtering.
  final Iterable<CommandContribution> Function() command_contributions;

  /// Runs the repository quality gate.
  ///
  /// By default, the quality gate covers the entire workspace.
  ///
  /// If [package_name] is provided, formatting, static analysis,
  /// and tests are restricted to that workspace member.
  ///
  /// Dependency resolution remains workspace-wide because all
  /// packages share the same Pub Workspace dependency resolution.
  ///
  /// The command stops at the first failed verification stage.
  ///
  /// Returns the failing command's exit status, or
  /// [RudraExitCode.success] when all stages pass.
  Future<int> check({String? package_name}) async {
    final dependency_status = await _run_dart(['pub', 'get']);

    if (dependency_status != RudraExitCode.success.value) {
      return dependency_status;
    }

    final selection = await _resolve_package_path(package_name);

    if (selection.path == null) {
      return selection.exit_code;
    }

    final target_path = selection.path!;

    final stages = <List<String>>[
      ['format', '--output=none', '--set-exit-if-changed', target_path],
      ['analyze', target_path],
    ];

    for (final arguments in stages) {
      final status = await _run_dart(arguments);

      if (status != RudraExitCode.success.value) {
        return status;
      }
    }

    return test(package_name: package_name);
  }

  /// Formats the entire workspace or a selected package.
  ///
  /// Package selection is resolved from the Dart workspace.
  /// Formatting modifies source files.
  Future<int> format({String? package_name}) async {
    final selection = await _resolve_package_path(package_name);

    if (selection.path == null) {
      return selection.exit_code;
    }

    return _run_dart(['format', selection.path!]);
  }

  /// Formats and verifies the selected workspace scope.
  ///
  /// Delegates verification to [check], preserving its analysis,
  /// testing, dependency resolution, and failure behavior.
  ///
  /// Stops immediately if formatting fails.
  ///
  /// Run from a Rudra checkout with the workspace toolchain available on PATH.
  ///
  /// ```dart
  /// import 'dart:io';
  ///
  /// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
  ///
  /// Future<void> main() async {
  ///   final tasks = DevTasks(Directory.current, command_contributions: () => []);
  ///   // returns: DevTasks
  ///
  ///   await tasks.verify(package_name: 'rudra_persistence_sqlite');
  ///   // returns: the verification process exit code, 0 when all stages pass
  /// }
  /// ```
  Future<int> verify({String? package_name}) async {
    final format_status = await format(package_name: package_name);

    if (format_status != RudraExitCode.success.value) {
      return format_status;
    }

    return check(package_name: package_name);
  }

  /// Generates Drift sources and verifies the workspace.
  ///
  /// Use [migrate] when the database schema version changes.
  ///
  /// Stops immediately on failure and preserves the
  /// failing subprocess exit status.
  Future<int> generate() async {
    final dependency_status = await _run_dart(['pub', 'get']);

    if (dependency_status != RudraExitCode.success.value) {
      return dependency_status;
    }

    return _generate_and_verify();
  }

  /// Generates versioned Drift migration artifacts and verifies
  /// the complete workspace.
  ///
  /// The schema must already declare its intended new version.
  /// Generated migration steps may require manual implementation
  /// before the verification stage can pass.
  ///
  /// This command does not modify an application database.
  Future<int> migrate() async {
    final dependency_status = await _run_dart(['pub', 'get']);

    if (dependency_status != RudraExitCode.success.value) {
      return dependency_status;
    }

    final sqlite_directory = Directory(
      '${repo_root.path}/packages/persistence/sqlite',
    );

    final migration_status = await _run_dart([
      'run',
      'drift_dev',
      'make-migrations',
    ], working_directory: sqlite_directory);

    if (migration_status != RudraExitCode.success.value) {
      return migration_status;
    }

    return _generate_and_verify();
  }

  /// Regenerates Drift source code and runs the full quality gate.
  ///
  /// Shared by [generate] and [migrate] to avoid duplicated
  /// generation and verification logic.
  Future<int> _generate_and_verify() async {
    final sqlite_directory = Directory(
      '${repo_root.path}/packages/persistence/sqlite',
    );

    final generation_status = await _run_dart([
      'run',
      'build_runner',
      'build',
    ], working_directory: sqlite_directory);

    if (generation_status != RudraExitCode.success.value) {
      return generation_status;
    }

    return verify();
  }

  /// Runs static analysis across the workspace.
  ///
  /// Returns the analyzer's exit code without modifying source files.
  Future<int> analyze() => _run_dart(['analyze']);

  /// Executes the test suites of selected workspace packages.
  ///
  /// The workspace is queried dynamically to discover all members.
  /// Packages therefore require no manual test registration.
  ///
  /// [package_name] restricts execution to one workspace member.
  /// [test_name] filters matching test names using Dart's test runner.
  /// [tags] selects tests using Dart tag selectors.
  /// [exclude_tags] excludes tests using Dart tag selectors.
  ///
  /// Packages without test files are reported as skipped.
  ///
  /// Test suites execute sequentially, and execution stops on the
  /// first failing suite.
  ///
  /// An unknown package name or a selection with no runnable suites
  /// produces a nonzero status.
  ///
  /// Run from a Rudra checkout with the workspace toolchain available on PATH.
  ///
  /// ```dart
  /// import 'dart:io';
  ///
  /// import 'package:rudra_cli/src/features/dev_tools/application/dev_tasks.dart';
  ///
  /// Future<void> main() async {
  ///   final tasks = DevTasks(Directory.current, command_contributions: () => []);
  ///   // returns: DevTasks
  ///
  ///   final status = await tasks.test(
  ///     package_name: 'rudra_target_contracts',
  ///     test_name: 'TargetDescriptor',
  ///   ); // returns: the test process exit code, 0 when the selected tests pass
  /// }
  /// ```
  Future<int> test({
    String? package_name,
    String? test_name,
    String? tags,
    String? exclude_tags,
  }) async {
    final discovery = await _discover_workspace_packages();

    if (discovery.packages == null) {
      return discovery.exit_code;
    }

    final packages = discovery.packages!;

    final selected_packages = package_name == null
        ? packages
        : packages.where((package) => package.name == package_name).toList();

    if (selected_packages.isEmpty) {
      _error_output.writeln('Unknown workspace package: $package_name');
      return RudraExitCode.invalid_usage.value;
    }

    final test_arguments = build_test_arguments(
      test_name: test_name,
      tags: tags,
      exclude_tags: exclude_tags,
    );

    var executed = 0;
    var skipped = 0;

    for (final package in selected_packages) {
      final package_directory = Directory('${repo_root.path}/${package.path}');

      final test_directory = Directory('${package_directory.path}/test');

      if (!test_directory.existsSync()) {
        _output.writeln('SKIP ${package.name} (no test directory)');
        skipped++;
        continue;
      }

      // Only actual Dart test files make a suite runnable.
      // Symbolic links are not followed during discovery.
      final has_tests = test_directory
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .any((file) => file.path.endsWith('_test.dart'));

      if (!has_tests) {
        _output.writeln('SKIP ${package.name} (no test files)');
        skipped++;
        continue;
      }

      _output.writeln('TEST ${package.name}');

      final status = await _run_dart(
        test_arguments,
        working_directory: package_directory,
      );

      if (status != RudraExitCode.success.value) {
        return status;
      }

      executed++;
    }

    _output.writeln('Test summary: $executed suites passed, $skipped skipped.');

    if (executed == 0) {
      _error_output.writeln('No runnable test suites were discovered.');
      return RudraExitCode.software_error.value;
    }

    return RudraExitCode.success.value;
  }

  /// Default location of production build outputs.
  Directory get production_output =>
      Directory('${repo_root.path}/build/rudra-cli');

  /// Locates the application's distributable bundle in a Dart build directory.
  Directory production_bundle(Directory output) => Directory(
    '${output.path}/bundle${Platform.isMacOS ? '/${MacOsResourceLayout.bundle_name}' : ''}',
  );

  /// Builds and verifies the production Rudra CLI bundle.
  ///
  /// Dart builds the shared entrypoint in the default production profile.
  /// After compilation, the executable is checked for visibility and dispatch
  /// of development command paths.
  ///
  /// Returns a nonzero status on compilation or verification failure.
  /// [output_directory] optionally isolates the build for an acceptance run.
  /// [run] lets acceptance manage subprocess deadlines and capture evidence.
  Future<int> build({
    Directory? output_directory,
    Future<ProcessResult> Function(String, List<String>)? run,
  }) async {
    output_directory ??= production_output;

    await output_directory.create(recursive: true);

    // The host links SQLite through a Dart build hook. Keep its native
    // library alongside the executable. Dart replaces the output directory,
    // so use a dedicated location for the CLI bundle.
    // Dart build cli uses the default compile environment. The development
    // define used to launch this process is not forwarded to the compiler.
    final arguments = [
      'build',
      'cli',
      '--target=apps/cli/bin/rudra.dart',
      '--output=${output_directory.path}',
    ];
    final status = run == null
        ? await _run_dart(arguments)
        : (await run(Platform.resolvedExecutable, arguments)).exitCode;

    if (status != 0) {
      return status;
    }

    final bundle = production_bundle(output_directory);
    if (Platform.isMacOS) {
      final contents = await Directory('${bundle.path}/Contents')
          .create(recursive: true);
      final raw = bundle.parent.path;
      await Directory('$raw/bin').rename('${contents.path}/MacOS');
      await Directory(
        '$raw/lib',
      ).rename('${bundle.path}/${MacOsResourceLayout.library_relative_path}');
      await File('${contents.path}/Info.plist')
          .writeAsString(MacOsResourceLayout.info_plist);
      final agent = await File(
        '${bundle.path}/${MacOsResourceLayout.login_agent_path}',
      ).create(recursive: true);
      await agent.writeAsString(MacOsResourceLayout.login_agent_plist);
      const codesign = '/usr/bin/codesign';
      final args = ['--force', '--deep', '--sign', '-', bundle.path];
      final signing = await (run ?? Process.run)(codesign, args);
      if (signing.exitCode != 0) {
        _error_output.write(signing.stderr);
        return signing.exitCode;
      }
    }

    return verify_production_bundle(bundle, run: run);
  }

  /// Builds the production bundle after the developer consents to provisioning.
  ///
  /// Returns the verified source path or throws if the build fails.
  Future<String> prepare_host_bundle() async {
    final status = await build();
    if (status != RudraExitCode.success.value) {
      throw StateError('Building Rudra failed with status $status.');
    }
    return production_bundle(production_output).path;
  }

  /// Verifies compiled help and dispatch against the declared command tree.
  ///
  /// [run] optionally lets native acceptance capture subprocess evidence.
  /// Returns the executable's failure status when help fails, or the build
  /// verification failure status when the command surface is incompatible.
  Future<int> verify_production_bundle(
    Directory bundle, {
    Future<ProcessResult> Function(String, List<String>)? run,
  }) async {
    final relative_path = Platform.isMacOS
        ? MacOsResourceLayout.executable_relative_path
        : Platform.isWindows
        ? 'bin/rudra.exe'
        : 'bin/rudra';
    final binary_path = '${bundle.absolute.path}/$relative_path';

    Future<ProcessResult> execute(List<String> arguments) => run == null
        ? Process.run(binary_path, arguments, workingDirectory: bundle.path)
        : run(binary_path, arguments);

    try {
      final result = await execute(['--help']);
      if (result.exitCode != RudraExitCode.success.value) {
        _error_output.write(result.stderr);
        return result.exitCode;
      }

      final help = result.stdout as String;
      if (!_lists_command(help, 'about')) {
        _error_output.writeln(
          'Production help does not list the about command.',
        );
        return _verification_failed;
      }

      final help_by_parent = <String, String>{'': help};
      for (final (path, blocked_at) in _development_paths(
        command_contributions(),
      )) {
        final parent = path.sublist(0, blocked_at);
        final parent_key = parent.join(' ');
        final blocked_name = path[blocked_at];
        if (!help_by_parent.containsKey(parent_key)) {
          final result = await execute([...parent, '--help']);
          if (result.exitCode != RudraExitCode.success.value) {
            _error_output.writeln(
              'Cannot read production help for $parent_key.',
            );
            _error_output.write(result.stderr);
            return result.exitCode;
          }
          help_by_parent[parent_key] = result.stdout as String;
        }

        if (_lists_command(help_by_parent[parent_key]!, blocked_name)) {
          _error_output.writeln(
            'Development command listed in production help: ${path.join(' ')}',
          );
          return _verification_failed;
        }

        // Built-in help resolves hidden commands and aliases. The separator
        // protects literal names and tests resolution before running any action.
        final lookup = await execute(['help', '--', ...path]);
        if (lookup.exitCode != RudraExitCode.invalid_usage.value) {
          _error_output.writeln(
            'Development command exposed in production: ${path.join(' ')}',
          );
          return _verification_failed;
        }

        final dispatch = await execute(path);
        final unknown = blocked_at == 0 ? 'command' : 'subcommand';
        if (dispatch.exitCode != RudraExitCode.invalid_usage.value ||
            !(dispatch.stderr as String).contains(
              'Could not find a $unknown named "$blocked_name"',
            )) {
          _error_output.writeln(
            'Production did not reject development dispatch: ${path.join(' ')}',
          );
          return _verification_failed;
        }
      }
    } on ProcessException catch (error) {
      _error_output.writeln(error);
      return _verification_failed;
    }

    _output.writeln('Production build verified: $binary_path');
    return RudraExitCode.success.value;
  }

  /// Matches the leading command field in the generated args help table.
  bool _lists_command(String help, String name) =>
      RegExp('^  ${RegExp.escape(name)} +', multiLine: true).hasMatch(help);

  /// Enumerates development-only paths, including inherited exclusions and
  /// every alias spelling. [blocked_at] identifies the first unavailable token.
  Iterable<(List<String>, int)> _development_paths(
    Iterable<CommandContribution> contributions, {
    List<String> parent = const [],
    int? blocked_at,
  }) sync* {
    for (final contribution in contributions) {
      final first_unavailable =
          blocked_at ??
          (contribution.availability == CommandAvailability.development
              ? parent.length
              : null);
      for (final name in [contribution.name, ...contribution.aliases]) {
        final path = [...parent, name];
        if (first_unavailable != null) yield (path, first_unavailable);
        yield* _development_paths(
          contribution.subcommands,
          parent: path,
          blocked_at: first_unavailable,
        );
      }
    }
  }

  /// Resolves a workspace package to its repository-relative path.
  ///
  /// A null package selects the entire workspace.
  ///
  /// Invalid package names return a typed usage error.
  /// Discovery failures preserve their original exit status.
  Future<({int exit_code, String? path})> _resolve_package_path(
    String? package_name,
  ) async {
    if (package_name == null) {
      return (exit_code: RudraExitCode.success.value, path: '.');
    }

    final discovery = await _discover_workspace_packages();

    if (discovery.packages == null) {
      return (exit_code: discovery.exit_code, path: null);
    }

    for (final package in discovery.packages!) {
      if (package.name == package_name) {
        return (exit_code: RudraExitCode.success.value, path: package.path);
      }
    }

    _error_output.writeln('Unknown workspace package: $package_name');

    return (exit_code: RudraExitCode.invalid_usage.value, path: null);
  }

  /// Discovers the package names and paths in the current workspace.
  ///
  /// Uses Dart's workspace listing rather than maintaining a separate
  /// package registry in Rudra.
  ///
  /// The returned record contains:
  /// - `exit_code`: the outcome of the discovery operation.
  /// - `packages`: the discovered packages, or null on failure.
  ///
  /// A failed Dart subprocess retains its original exit status.
  /// Unexpected output formats produce a Rudra software error.
  ///
  /// This method performs no filesystem cleanup operations.
  Future<({int exit_code, List<WorkspacePackage>? packages})>
  _discover_workspace_packages() async {
    final ProcessResult result;

    try {
      result = await Process.run('dart', [
        'pub',
        'workspace',
        'list',
      ], workingDirectory: repo_root.path);
    } on ProcessException catch (error) {
      _error_output.writeln(error);

      return (exit_code: RudraExitCode.software_error.value, packages: null);
    }

    if (result.exitCode != RudraExitCode.success.value) {
      _error_output.write(result.stderr);

      return (exit_code: result.exitCode, packages: null);
    }

    try {
      final packages = parse_workspace_packages(result.stdout as String);

      return (exit_code: RudraExitCode.success.value, packages: packages);
    } on FormatException catch (error) {
      _error_output.writeln(error);

      return (exit_code: RudraExitCode.software_error.value, packages: null);
    }
  }

  /// Starts a Dart subprocess and forwards its terminal output.
  ///
  /// [arguments] contains the Dart CLI arguments without the
  /// executable name.
  ///
  /// [working_directory] overrides the repository root when provided.
  ///
  /// Returns the child's exit code, or `1` if process startup fails.
  Future<int> _run_dart(
    List<String> arguments, {
    Directory? working_directory,
  }) async {
    _output.writeln('> dart ${arguments.join(' ')}');

    try {
      // Preserve terminal capabilities for regular verification commands. An
      // injected sink cannot be inherited as a child process file descriptor.
      final inherit_terminal =
          identical(_output, stdout) && identical(_error_output, stderr);
      final process = await Process.start(
        'dart',
        arguments,
        workingDirectory: (working_directory ?? repo_root).path,
        mode: inherit_terminal
            ? ProcessStartMode.inheritStdio
            : ProcessStartMode.normal,
      );

      if (!inherit_terminal) {
        // Drain both streams concurrently so large diagnostics cannot block
        // the child while the caller waits for stdout or the exit status.
        await Future.wait<void>([
          process.stdout
              .transform(systemEncoding.decoder)
              .forEach(_output.write),
          process.stderr
              .transform(systemEncoding.decoder)
              .forEach(_error_output.write),
          process.stdin.close(),
        ]);
      }

      return await process.exitCode;
    } on ProcessException catch (error) {
      _error_output.writeln(error);
      return 1;
    }
  }
}
