import 'dart:async';

import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_runner.dart';
import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_step.dart';
import 'package:test/test.dart';

/// Verifies ordered service operation execution independently
/// of native service implementations.
///
/// No test acquires native resources, invokes operating-system
/// commands or modifies filesystem state.
void main() {
  group('ServiceOperationRunner', () {
    test('returns the original context for an empty operation', () async {
      const runner = ServiceOperationRunner<Object>();

      final context = Object();

      final result = await runner.run(context: context, steps: []);

      expect(result, same(context));
    });

    test('executes steps in their declared order', () async {
      const runner = ServiceOperationRunner<int>();

      final executions = <String>[];

      final result = await runner.run(
        context: 0,
        steps: [
          _TestStep((context) async {
            executions.add('first');

            return context + 1;
          }),
          _TestStep((context) async {
            executions.add('second');

            return context + 2;
          }),
          _TestStep((context) async {
            executions.add('third');

            return context + 3;
          }),
        ],
      );

      expect(executions, ['first', 'second', 'third']);

      expect(result, 6);
    });

    test('propagates the exact context returned by each step', () async {
      const runner = ServiceOperationRunner<Object>();

      final initial = Object();
      final intermediate = Object();
      final completed = Object();

      final result = await runner.run(
        context: initial,
        steps: [
          _TestStep((context) async {
            expect(context, same(initial));

            return intermediate;
          }),
          _TestStep((context) async {
            expect(context, same(intermediate));

            return completed;
          }),
        ],
      );

      expect(result, same(completed));
    });

    test('supports steps that preserve the existing context', () async {
      const runner = ServiceOperationRunner<Object>();

      final context = Object();

      final result = await runner.run(
        context: context,
        steps: [
          _TestStep((current) async => current),
          _TestStep((current) async => current),
        ],
      );

      expect(result, same(context));
    });

    test('awaits each step before executing the next', () async {
      const runner = ServiceOperationRunner<int>();

      final entered = Completer<void>();
      final release = Completer<void>();

      var subsequent_executed = false;

      final execution = runner.run(
        context: 0,
        steps: [
          _TestStep((context) async {
            entered.complete();

            await release.future;

            return context + 1;
          }),
          _TestStep((context) async {
            subsequent_executed = true;

            return context + 1;
          }),
        ],
      );

      await entered.future;

      try {
        expect(subsequent_executed, isFalse);
      } finally {
        release.complete();
      }

      expect(await execution, 2);
      expect(subsequent_executed, isTrue);
    });

    test('retains the declared sequence throughout execution', () async {
      const runner = ServiceOperationRunner<int>();

      final entered = Completer<void>();
      final release = Completer<void>();

      final executions = <String>[];

      final steps = <ServiceOperationStep<int>>[
        _TestStep((context) async {
          executions.add('first');

          entered.complete();

          await release.future;

          return context + 1;
        }),
        _TestStep((context) async {
          executions.add('second');

          return context + 1;
        }),
      ];

      final execution = runner.run(context: 0, steps: steps);

      await entered.future;

      try {
        // Changing the original collection must not modify the
        // operation that has already captured its step sequence.
        steps
          ..clear()
          ..add(
            _TestStep((context) async {
              fail('An undeclared step must not execute.');
            }),
          );
      } finally {
        release.complete();
      }

      expect(await execution, 2);

      expect(executions, ['first', 'second']);
    });

    test('executes repeated step instances as explicitly declared', () async {
      const runner = ServiceOperationRunner<int>();

      var executions = 0;

      final step = _TestStep<int>((context) async {
        executions++;

        return context + 1;
      });

      final result = await runner.run(context: 0, steps: [step, step, step]);

      expect(executions, 3);
      expect(result, 3);
    });

    test('propagates failures without executing subsequent steps', () async {
      const runner = ServiceOperationRunner<int>();

      final failure = StateError('Operation failed.');

      final executions = <String>[];

      await expectLater(
        runner.run(
          context: 0,
          steps: [
            _TestStep((context) async {
              executions.add('first');

              return context + 1;
            }),
            _TestStep((context) async {
              executions.add('failing');

              throw failure;
            }),
            _TestStep((context) async {
              executions.add('subsequent');

              return context + 1;
            }),
          ],
        ),
        throwsA(same(failure)),
      );

      expect(executions, ['first', 'failing']);
    });

    test('propagates synchronous step execution failures', () async {
      const runner = ServiceOperationRunner<int>();

      final failure = StateError('Synchronous operation failure.');

      await expectLater(
        runner.run(
          context: 0,
          steps: [
            _TestStep((context) {
              throw failure;
            }),
            _TestStep((context) async {
              fail('Subsequent steps must not execute.');
            }),
          ],
        ),
        throwsA(same(failure)),
      );
    });

    test('does not retain context between independent invocations', () async {
      const runner = ServiceOperationRunner<int>();

      final step = _TestStep<int>((context) async => context + 1);

      final first = await runner.run(context: 10, steps: [step]);

      final second = await runner.run(context: 100, steps: [step]);

      expect(first, 11);
      expect(second, 101);
    });

    test(
      'supports a subsequent invocation after an execution failure',
      () async {
        const runner = ServiceOperationRunner<int>();

        await expectLater(
          runner.run(
            context: 0,
            steps: [
              _TestStep((context) async {
                throw StateError('First operation failed.');
              }),
            ],
          ),
          throwsStateError,
        );

        final result = await runner.run(
          context: 10,
          steps: [_TestStep((context) async => context + 1)],
        );

        expect(result, 11);
      },
    );
  });
}

/// Synthetic operation step delegating execution to a test-owned
/// callback.
///
/// Allows each test to control context propagation, asynchronous
/// completion and execution failures.
final class _TestStep<T> implements ServiceOperationStep<T> {
  /// Creates a step backed by the supplied execution callback.
  const _TestStep(this._execute);

  /// Test-owned operation implementation.
  final Future<T> Function(T context) _execute;

  /// Executes the test callback using the supplied [context].
  ///
  /// Returns the callback's resulting context.
  ///
  /// Synchronous and asynchronous callback failures propagate.
  @override
  Future<T> execute(T context) {
    return _execute(context);
  }
}
