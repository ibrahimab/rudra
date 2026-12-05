import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_target_inspection/rudra_target_inspection.dart';

import '../../../core/rendering/bare/helpers/terminal_output.dart';

/// Provides a development playground for experimenting with Rudra APIs.
///
/// This command intentionally permits direct experimentation with
/// authoritative SDK capabilities without requiring host connectivity.
///
/// It must not be registered in the production CLI.
///
/// Example:
/// ```bash
/// ./rudra playground traversal
/// ```
///
/// Example
///
/// From a development checkout on macOS, ./rudra playground traversal executes
/// the traversal experiment under the playground group.
final class PlaygroundCommand extends Command<int> {
  /// Canonical CLI name used by the command contribution.
  static const command_name = 'traversal';

  /// Borrows [sink] for the experiment's report.
  PlaygroundCommand(StringSink sink) : _sink = sink;

  final StringSink _sink;

  /// Command invocation identifier.
  @override
  String get name => command_name;

  /// Description displayed in the development CLI help.
  @override
  String get description =>
      'Experiment with scope composition and filesystem traversal.';

  /// Executes the current playground experiment.
  ///
  /// Renders requested and effective scope declarations as trees,
  /// prints incremental filesystem observations and displays
  /// the resulting traversal coverage.
  ///
  /// Returns zero when the experiment finishes normally.
  /// Unexpected execution failures propagate.
  @override
  Future<int> run() async {
    final output = TerminalOutput(sink: _sink);

    final sdk = FilesystemCapabilities(target: MacOsTargetTraversal());

    final base = TargetPath('${Directory.current.path}/packages/scope');

    final semantics = sdk.scope.path_semantics;

    /// Renders [selections] as a sparse lexical tree.
    ///
    /// Structural ancestors are displayed without implying that
    /// they are selected or have been inspected.
    void print_scope(Iterable<ScopeSelection> selections) {
      final declarations = <String, bool>{};
      final children = <String, Set<String>>{};

      // Construct a presentation tree exclusively from declarations.
      for (final selection in selections) {
        declarations[selection.path.value] = selection.included;

        var parent = base;

        for (final component in semantics.relative_components(
          base,
          selection.path,
        )) {
          children.putIfAbsent(parent.value, () => <String>{}).add(component);

          parent = semantics.child(parent, component);
        }
      }

      /// Formats the explicit selection state of [path].
      ///
      /// [name] supplies the displayed filesystem component.
      ///
      /// Returns a styled inclusion, exclusion or structural
      /// ancestor label.
      String selection_label(TargetPath path, String name) {
        final included = declarations[path.value];
        final safe_name = output.safe(name);

        return switch (included) {
          true =>
            '${output.color('[+]', TerminalOutput.green)} '
                '${output.color(safe_name, TerminalOutput.green)}',
          false =>
            '${output.color('[-]', TerminalOutput.red)} '
                '${output.color(safe_name, TerminalOutput.red)}',
          null =>
            '${output.color('[ ]', TerminalOutput.dim)} '
                '${output.color(safe_name, TerminalOutput.dim)}',
        };
      }

      /// Renders the declared descendants of [parent].
      ///
      /// [prefix] retains the indentation and tree connectors
      /// inherited from previously rendered ancestors.
      void render_children(TargetPath parent, String prefix) {
        final names = children[parent.value]?.toList() ?? [];
        names.sort();

        for (var index = 0; index < names.length; index++) {
          final name = names[index];
          final path = semantics.child(parent, name);
          final is_last = index == names.length - 1;

          final connector = is_last ? '└── ' : '├── ';

          output.writeln(
            '${output.color('$prefix$connector', TerminalOutput.dim)}'
            '${selection_label(path, name)}',
          );

          render_children(path, '$prefix${is_last ? '    ' : '│   '}');
        }
      }

      output.writeln(selection_label(base, base.value));

      render_children(base, '');

      output.writeln();

      output.field('Declarations', declarations.length, TerminalOutput.cyan);
    }

    // Compose the requested filesystem selection.
    final scope = sdk.scope
        .compose(base: base)
        .include(TargetPath('${base.value}/lib'))
        .include(TargetPath('${base.value}/lib/src'))
        .include(TargetPath('${base.value}/test'))
        .exclude(TargetPath('${base.value}/lib/src/scope_builder.dart'))
        .build();

    output.heading('Requested scope');

    print_scope(scope.selections);

    // Resolve selection inheritance and redundant declarations.
    final effective_scope = sdk.tree_shaking.shake(scope);

    output.heading('Effective scope');

    print_scope(effective_scope.declarations);

    output.field(
      'Redundant declarations',
      scope.selections.length - effective_scope.declarations.length,
      TerminalOutput.yellow,
    );

    output.field('Empty scope', effective_scope.is_empty);

    output.heading('Filesystem traversal');

    output.writeln(
      output.color(
        output.safe(base.value),
        TerminalOutput.bold + TerminalOutput.blue,
      ),
    );

    final stopwatch = Stopwatch()..start();

    // Consume observations incrementally without accumulating
    // the discovered filesystem into a presentation tree.
    final result = await sdk.traversal.traverse(
      scope: effective_scope,
      on_observation: (observation) {
        final entry = observation.entry;
        final issue = observation.issue;

        if (entry != null) {
          final components = semantics.relative_components(base, entry.path);

          final depth = components.length;
          final indent = '    ' * depth;

          final name = components.isEmpty ? base.value : components.last;

          final marker = switch (entry.kind) {
            FilesystemEntryKind.directory => output.color(
              '[DIR]',
              TerminalOutput.blue,
            ),
            FilesystemEntryKind.regularFile => output.color(
              '[FILE]',
              TerminalOutput.green,
            ),
            FilesystemEntryKind.symbolicLink => output.color(
              '[LINK]',
              TerminalOutput.magenta,
            ),
            FilesystemEntryKind.other => output.color(
              '[OTHER]',
              TerminalOutput.yellow,
            ),
          };

          final size = entry.kind == FilesystemEntryKind.regularFile
              ? output.color(
                  ' (${output.format_size(entry.metadata.logical_size_bytes)})',
                  TerminalOutput.dim,
                )
              : '';

          output.writeln('$indent$marker ${output.safe(name)}$size');
        }

        if (issue != null) {
          output.writeln(
            '    ${output.color('[ISSUE]', TerminalOutput.red)} '
            '${output.safe(issue.path.value)}',
          );

          output.writeln(
            '        ${output.color(output.safe(issue.message), TerminalOutput.yellow)}',
          );
        }
      },
    );

    stopwatch.stop();

    output.heading('Traversal result');

    final coverage = result.coverage;

    output.field('Status', result.status.name, TerminalOutput.cyan);

    output.field('Requested base', base.value);

    output.field('Established base', result.established_base?.value);

    output.field(
      'Coverage',
      coverage.is_complete ? 'COMPLETE' : 'INCOMPLETE',
      coverage.is_complete ? TerminalOutput.green : TerminalOutput.yellow,
    );

    output.field(
      'Observed entries',
      coverage.observed_entries,
      TerminalOutput.green,
    );

    output.field('Directories enumerated', coverage.enumerated_directories);

    output.field(
      'Expected exclusions',
      coverage.exclusion_count,
      TerminalOutput.yellow,
    );

    output.field(
      'Inspection issues',
      coverage.issue_count,
      coverage.issue_count == 0 ? TerminalOutput.green : TerminalOutput.red,
    );

    output.field(
      'Execution time',
      '${stopwatch.elapsedMilliseconds} ms',
      TerminalOutput.cyan,
    );

    if (coverage.exclusion_samples.isNotEmpty) {
      output.heading('Exclusions');

      for (final exclusion in coverage.exclusion_samples) {
        output.writeln(
          '  ${output.color('[-]', TerminalOutput.yellow)} '
          '${output.safe(exclusion.path.value)} '
          '${output.color('(${exclusion.reason.name})', TerminalOutput.dim)}',
        );
      }
    }

    if (coverage.issue_counts.isNotEmpty) {
      output.heading('Issue breakdown');

      for (final issue in coverage.issue_counts.entries) {
        output.field(issue.key.name, issue.value, TerminalOutput.red);
      }
    }

    output.writeln();

    return 0;
  }
}
