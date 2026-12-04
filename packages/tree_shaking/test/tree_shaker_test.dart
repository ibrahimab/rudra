import 'dart:math';

import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:rudra_tree_shaking/rudra_tree_shaking.dart';
import 'package:test/test.dart';

/// Deterministic number of generated selection combinations.
const _generated_case_count = 128;

/// Fixed random seed for reproducible selection tests.
const _random_seed = 42;

/// Shared lexical path policy used by these tests.
const _semantics = PosixTargetPathSemantics();

/// Shared pure scope resolver.
const _shaker = TreeShaker();

/// Constructs an explicit scope without native filesystem access.
RequestedScope _request(Iterable<ScopeSelection> selections) {
  return RequestedScope.explicit(
    base: TargetPath('/workspace'),
    path_semantics: _semantics,
    selections: selections,
  );
}

/// Returns comparable effective declarations.
List<String> _declarations(EffectiveScope scope) {
  return scope.declarations
      .map(
        (selection) =>
            '${selection.included ? '+' : '-'}${selection.path.value}',
      )
      .toList();
}

/// Resolves the effective branch corresponding to [path].
ScopeBranch _branch(EffectiveScope scope, String path) {
  var branch = scope.root;

  for (final component in _semantics.relative_components(
    scope.base,
    TargetPath(path),
  )) {
    branch = branch.child(component);
  }

  return branch;
}

/// Independently evaluates the nearest explicit declaration.
///
/// Provides a simple reference implementation for generated
/// semantic-equivalence tests.
bool _reference_selection(RequestedScope requested, TargetPath path) {
  var included = requested.includes_entire_base;
  var nearest_depth = -1;

  for (final declaration in requested.selections) {
    final applies =
        _semantics.is_same_path(declaration.path, path) ||
        _semantics.is_ancestor(declaration.path, path);

    if (!applies) {
      continue;
    }

    final depth = _semantics.components(declaration.path).length;

    if (depth > nearest_depth) {
      nearest_depth = depth;
      included = declaration.included;
    }
  }

  return included;
}

/// Verifies pure filesystem selection resolution.
void main() {
  group('TreeShaker', () {
    test('preserves default entire-base selection', () {
      final effective = _shaker.shake(
        RequestedScope.entire(
          base: TargetPath('/workspace'),
          path_semantics: _semantics,
        ),
      );

      expect(effective.is_empty, isFalse);
      expect(_declarations(effective), ['+/workspace']);
      expect(effective.root.child('new-file').included, isTrue);
    });

    test('preserves explicitly empty selection', () {
      final effective = _shaker.shake(_request([]));

      expect(effective.is_empty, isTrue);
      expect(effective.declarations, isEmpty);
      expect(effective.root.child('new-file').included, isFalse);
    });

    test('removes redundant descendant inclusions', () {
      final effective = _shaker.shake(
        _request([
          ScopeSelection.include(TargetPath('/workspace/projects')),
          ScopeSelection.include(TargetPath('/workspace/projects/frontend')),
          ScopeSelection.include(TargetPath('/workspace/projects/backend')),
          ScopeSelection.include(TargetPath('/workspace/downloads')),
          ScopeSelection.exclude(
            TargetPath('/workspace/projects/node_modules'),
          ),
          ScopeSelection.exclude(TargetPath('/workspace/downloads/personal')),
        ]),
      );

      expect(_declarations(effective), [
        '+/workspace/downloads',
        '-/workspace/downloads/personal',
        '+/workspace/projects',
        '-/workspace/projects/node_modules',
      ]);
    });

    test('re-includes a descendant of an excluded directory', () {
      final effective = _shaker.shake(
        _request([
          ScopeSelection.include(TargetPath('/workspace')),
          ScopeSelection.exclude(TargetPath('/workspace/projects')),
          ScopeSelection.include(
            TargetPath('/workspace/projects/frontend/app'),
          ),
        ]),
      );

      expect(
        _branch(effective, '/workspace/projects').state,
        ScopeSelectionState.partiallySelected,
      );

      expect(
        _branch(effective, '/workspace/projects/frontend').state,
        ScopeSelectionState.partiallySelected,
      );

      expect(
        _branch(effective, '/workspace/projects/frontend/app').included,
        isTrue,
      );

      expect(
        _branch(effective, '/workspace/projects/backend').has_inclusion,
        isFalse,
      );

      expect(
        _branch(
          effective,
          '/workspace/projects/frontend/new-sibling',
        ).has_inclusion,
        isFalse,
      );
    });

    test('supports alternating inclusion and exclusion transitions', () {
      final effective = _shaker.shake(
        _request([
          ScopeSelection.include(TargetPath('/workspace/projects')),
          ScopeSelection.exclude(TargetPath('/workspace/projects/cache')),
          ScopeSelection.include(TargetPath('/workspace/projects/cache/app')),
          ScopeSelection.exclude(
            TargetPath('/workspace/projects/cache/app/private'),
          ),
        ]),
      );

      expect(
        _branch(effective, '/workspace/projects/cache/app/public').included,
        isTrue,
      );

      expect(
        _branch(effective, '/workspace/projects/cache/app/private').included,
        isFalse,
      );

      expect(
        _branch(effective, '/workspace/projects/cache/other').included,
        isFalse,
      );
    });

    test('retains original spelling evidence after reduction', () {
      final effective = _shaker.shake(
        _request([
          ScopeSelection.include(TargetPath('/workspace/projects')),
          ScopeSelection.include(TargetPath('/workspace/projects/frontend')),
        ]),
      );

      expect(_declarations(effective), ['+/workspace/projects']);

      expect(effective.declared_names_for(TargetPath('/workspace/projects')), [
        'frontend',
      ]);
    });

    test('does not depend on declaration insertion order', () {
      final selections = [
        ScopeSelection.include(TargetPath('/workspace/projects')),
        ScopeSelection.exclude(TargetPath('/workspace/projects/cache')),
        ScopeSelection.include(TargetPath('/workspace/projects/cache/app')),
      ];

      expect(
        _declarations(_shaker.shake(_request(selections))),
        _declarations(_shaker.shake(_request(selections.reversed))),
      );
    });

    test('tree shaking is idempotent', () {
      final first = _shaker.shake(
        _request([
          ScopeSelection.include(TargetPath('/workspace/projects')),
          ScopeSelection.include(TargetPath('/workspace/projects/frontend')),
          ScopeSelection.exclude(TargetPath('/workspace/projects/cache')),
        ]),
      );

      final second = _shaker.shake(first.to_requested());

      expect(_declarations(second), _declarations(first));
    });

    test('preserves nearest-ancestor semantics for generated scopes', () {
      final random = Random(_random_seed);

      final declaration_paths = [
        '/workspace',
        '/workspace/a',
        '/workspace/a/b',
        '/workspace/a/b/c',
        '/workspace/a/d',
        '/workspace/e',
        '/workspace/e/f',
      ];

      final observed_paths = [
        ...declaration_paths,
        '/workspace/new',
        '/workspace/a/new',
        '/workspace/a/b/new',
        '/workspace/e/f/new',
        '/workspace/ab',
      ];

      for (var index = 0; index < _generated_case_count; index++) {
        final selections = <ScopeSelection>[];

        for (final path in declaration_paths) {
          if (random.nextBool()) {
            selections.add(
              random.nextBool()
                  ? ScopeSelection.include(TargetPath(path))
                  : ScopeSelection.exclude(TargetPath(path)),
            );
          }
        }

        final requested = _request(selections);
        final effective = _shaker.shake(requested);

        for (final path in observed_paths) {
          expect(
            _branch(effective, path).included,
            _reference_selection(requested, TargetPath(path)),
            reason: 'Generated scope $index, path $path',
          );
        }

        expect(
          _declarations(_shaker.shake(effective.to_requested())),
          _declarations(effective),
        );
      }
    });
  });
}
