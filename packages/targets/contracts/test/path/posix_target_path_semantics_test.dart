import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:test/test.dart';

/// Verifies strict target-native lexical filesystem semantics.
void main() {
  const semantics = PosixTargetPathSemantics();

  group('PosixTargetPathSemantics', () {
    test('represents the namespace root without components', () {
      expect(semantics.components(TargetPath('/')), isEmpty);
    });

    test('preserves complete path components', () {
      expect(semantics.components(TargetPath('/workspace/日本語/app')), [
        'workspace',
        '日本語',
        'app',
      ]);
    });

    test('determines strict component ancestry', () {
      expect(
        semantics.is_ancestor(
          TargetPath('/workspace/app'),
          TargetPath('/workspace/app/src'),
        ),
        isTrue,
      );
    });

    test('does not interpret textual prefixes as ancestry', () {
      expect(
        semantics.is_ancestor(
          TargetPath('/workspace/app'),
          TargetPath('/workspace/application'),
        ),
        isFalse,
      );
    });

    test('does not consider a path its own ancestor', () {
      expect(
        semantics.is_ancestor(
          TargetPath('/workspace'),
          TargetPath('/workspace'),
        ),
        isFalse,
      );
    });

    test('preserves case rather than guessing native equivalence', () {
      expect(
        semantics.is_same_path(
          TargetPath('/workspace/Cache'),
          TargetPath('/workspace/cache'),
        ),
        isFalse,
      );
    });

    test('returns relative components', () {
      expect(
        semantics.relative_components(
          TargetPath('/workspace'),
          TargetPath('/workspace/projects/app'),
        ),
        ['projects', 'app'],
      );
    });

    test('rejects paths outside the base', () {
      expect(
        () => semantics.relative_components(
          TargetPath('/workspace'),
          TargetPath('/workspace-other/app'),
        ),
        throwsArgumentError,
      );
    });

    test('rejects ambiguous absolute path syntax', () {
      for (final value in [
        'workspace',
        '/workspace/',
        '/workspace//app',
        '/workspace/./app',
        '/workspace/../app',
      ]) {
        expect(
          () => semantics.components(TargetPath(value)),
          throwsArgumentError,
          reason: value,
        );
      }
    });

    test('rejects invalid immediate child components', () {
      for (final name in ['', '.', '..', 'app/src', 'a\u0000b']) {
        expect(
          () => semantics.child(TargetPath('/workspace'), name),
          throwsArgumentError,
        );
      }
    });

    test('joins children below the namespace root correctly', () {
      expect(semantics.child(TargetPath('/'), 'workspace').value, '/workspace');
    });

    test('returned components are immutable', () {
      final components = semantics.components(TargetPath('/workspace/app'));

      expect(() => components.add('other'), throwsUnsupportedError);
    });
  });
}
