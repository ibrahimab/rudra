import 'package:rudra_scope/rudra_scope.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';
import 'package:test/test.dart';

/// Verifies immutable filesystem selection composition.
void main() {
  const composer = ScopeComposer(path_semantics: PosixTargetPathSemantics());

  final base = TargetPath('/workspace');

  group('ScopeComposer', () {
    test('distinguishes entire scope from explicit empty selection', () {
      final entire = composer.entire(base: base);
      final empty = composer.compose(base: base).build();

      expect(entire.includes_entire_base, isTrue);
      expect(empty.includes_entire_base, isFalse);

      expect(entire.selections, isEmpty);
      expect(empty.selections, isEmpty);
    });

    test('retains explicit inclusion and exclusion intent', () {
      final scope = composer
          .compose(base: base)
          .include(TargetPath('/workspace/projects'))
          .exclude(TargetPath('/workspace/projects/cache'))
          .build();

      expect(scope.selections.length, 2);
      expect(scope.selections.first.included, isTrue);
      expect(scope.selections.last.included, isFalse);
    });

    test('produces independent immutable snapshots', () {
      final builder = composer
          .compose(base: base)
          .include(TargetPath('/workspace/projects'));

      final first = builder.build();

      builder.include(TargetPath('/workspace/downloads'));

      final second = builder.build();

      expect(first.selections.length, 1);
      expect(second.selections.length, 2);

      expect(() => first.selections.clear(), throwsUnsupportedError);
    });

    test('coalesces identical declarations', () {
      final scope = composer
          .compose(base: base)
          .include(TargetPath('/workspace/projects'))
          .include(TargetPath('/workspace/projects'))
          .build();

      expect(scope.selections.length, 1);
    });

    test('rejects contradictory declarations', () {
      final builder = composer
          .compose(base: base)
          .include(TargetPath('/workspace/projects'))
          .exclude(TargetPath('/workspace/projects'));

      expect(builder.build, throwsArgumentError);
    });

    test('rejects selections outside the requested base', () {
      final builder = composer
          .compose(base: base)
          .include(TargetPath('/workspace-other/projects'));

      expect(builder.build, throwsArgumentError);
    });

    test('permits explicit declarations at the base itself', () {
      final scope = composer
          .compose(base: base)
          .include(base)
          .exclude(TargetPath('/workspace/cache'))
          .build();

      expect(scope.selections.first.path.value, base.value);
      expect(scope.selections.first.included, isTrue);
    });

    test('rejects relative base paths', () {
      expect(
        () => composer.compose(base: TargetPath('workspace')),
        throwsArgumentError,
      );
    });
  });
}
