import 'package:rudra_validation/rudra_validation.dart';
import 'package:test/test.dart';

/// Checks immutable registration, deterministic diagnostic order and
/// propagation of unexpected failures.
void main() {
  group('ValidatorRegistry', () {
    test('aggregates all validation issues in registration order', () {
      final calls = <String>[];

      final registry = ValidatorRegistry<int>([
        _Rule((value) {
          calls.add('first');

          return [
            const ValidationIssue(
              code: 'first.invalid',
              message: 'First invariant failed.',
            ),
          ];
        }),
        _Rule((value) {
          calls.add('second');

          return [
            const ValidationIssue(
              code: 'second.invalid',
              field: 'value',
              message: 'Second invariant failed.',
            ),
          ];
        }),
      ]);

      final result = registry.evaluate(0);

      expect(calls, ['first', 'second']);
      expect(result.is_valid, isFalse);
      expect(result.is_invalid, isTrue);

      expect(result.issues.map((issue) => issue.code), [
        'first.invalid',
        'second.invalid',
      ]);
    });

    test('preserves aggregate diagnostics across the exception boundary', () {
      final registry = ValidatorRegistry<int>([
        _Rule(
          (_) => [
            const ValidationIssue(
              code: 'invalid.first',
              message: 'First failure.',
            ),
            const ValidationIssue(
              code: 'invalid.second',
              message: 'Second failure.',
            ),
          ],
        ),
      ]);

      expect(
        () => registry.require_valid(0),
        throwsA(
          isA<ValidationException>()
              .having((error) => error.issues.length, 'issue count', 2)
              .having(
                (error) => error.result.is_invalid,
                'invalid result',
                isTrue,
              ),
        ),
      );

      expect(() => registry.require_valid(0), throwsArgumentError);
    });

    test('accepts a value satisfying every registered validator', () {
      final registry = ValidatorRegistry<int>([
        _Rule((_) => []),
        _Rule((_) => []),
      ]);

      expect(registry.evaluate(1).is_valid, isTrue);

      expect(() => registry.require_valid(1), returnsNormally);
    });

    test('supports an empty validator composition', () {
      final registry = ValidatorRegistry<int>([]);

      expect(registry.evaluate(1).issues, isEmpty);
      expect(registry.evaluate(1).is_valid, isTrue);
    });

    test('defensively copies its validator registration', () {
      final validators = <Validator<int>>[
        _Rule(
          (_) => [
            const ValidationIssue(
              code: 'retained',
              message: 'Retained validator.',
            ),
          ],
        ),
      ];

      final registry = ValidatorRegistry<int>(validators);

      validators.clear();

      expect(registry.validators.length, 1);
      expect(registry.evaluate(0).issues.single.code, 'retained');

      expect(registry.validators.clear, throwsUnsupportedError);
    });

    test('supports independently composed nested registries', () {
      final nested = ValidatorRegistry<int>([
        _Rule(
          (_) => [
            const ValidationIssue(
              code: 'nested.invalid',
              message: 'Nested validation failed.',
            ),
          ],
        ),
      ]);

      final registry = ValidatorRegistry<int>([
        nested,
        _Rule(
          (_) => [
            const ValidationIssue(
              code: 'outer.invalid',
              message: 'Outer validation failed.',
            ),
          ],
        ),
      ]);

      expect(registry.evaluate(0).issues.map((issue) => issue.code), [
        'nested.invalid',
        'outer.invalid',
      ]);
    });

    test('propagates unexpected validator execution failures', () {
      final failure = StateError('Validator execution failed.');

      final registry = ValidatorRegistry<int>([
        _Rule((_) => throw failure),
        _Rule((_) => fail('Unexpected continuation.')),
      ]);

      expect(() => registry.evaluate(0), throwsA(same(failure)));
    });
  });

  group('ValidationResult', () {
    test('retains an immutable copy of its issues', () {
      final issues = [
        const ValidationIssue(
          code: 'example.invalid',
          message: 'Example validation failed.',
        ),
      ];

      final result = ValidationResult(issues);

      issues.clear();

      expect(result.issues.length, 1);
      expect(result.issues.clear, throwsUnsupportedError);
    });

    test('successful results cannot become validation exceptions', () {
      expect(
        () => ValidationException(ValidationResult([])),
        throwsArgumentError,
      );
    });
  });
}

/// Independently executable validation rule used by registry tests.
final class _Rule implements Validator<int> {
  /// Creates a rule delegating to [callback].
  const _Rule(this.callback);

  /// Borrowed validation behavior.
  final Iterable<ValidationIssue> Function(int) callback;

  /// Returns diagnostics supplied by the fixture callback.
  @override
  Iterable<ValidationIssue> validate(int value) => callback(value);
}
