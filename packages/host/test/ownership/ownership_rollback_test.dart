import 'dart:io';

import 'package:rudra_host/src/ownership/ownership_rollback.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Exercises rollback deterministically, without inducing native close errors.
void main() {
  final acquisition_error = StateError(
    'subsequent ownership acquisition failed',
  );
  final acquisition_stack = StackTrace.fromString('original acquisition stack');
  final validation_error = FileSystemException('descriptor identity mismatch');
  final validation_stack = StackTrace.fromString('original validation stack');
  final inner_error = StateError('inner release failed');
  final inner_stack = StackTrace.fromString('inner disposal stack');
  final outer_error = StateError('machine release failed');
  final outer_stack = StackTrace.fromString('machine disposal stack');

  test(
    'successful rollback propagates the original acquisition error and stack',
    () async {
      final lease = _RecordingLease(() async {});
      try {
        await run_with_ownership_rollback<void>(
          lease,
          () => Future.error(acquisition_error, acquisition_stack),
        );
        fail('Expected acquisition to fail.');
      } on StateError catch (error, stack) {
        expect(error, same(acquisition_error));
        expect(stack.toString(), acquisition_stack.toString());
      }
      expect(lease.releases, 1);
    },
  );

  test(
    'subsequent acquisition and disposal failures preserve both stacks',
    () async {
      final machine = _RecordingLease(
        () => Future.error(outer_error, outer_stack),
      );
      await expectLater(
        run_with_ownership_rollback<void>(
          machine,
          () => Future.error(acquisition_error, acquisition_stack),
        ),
        throwsA(
          isA<OwnershipDisposalException>()
              .having(
                (error) => error.operation_error,
                'operation error',
                same(acquisition_error),
              )
              .having(
                (error) => error.operation_stack.toString(),
                'operation stack',
                acquisition_stack.toString(),
              )
              .having(
                (error) => error.disposal_error,
                'disposal error',
                same(outer_error),
              )
              .having(
                (error) => error.disposal_stack.toString(),
                'disposal stack',
                outer_stack.toString(),
              ),
        ),
      );
      expect(machine.releases, 1);
    },
  );

  test(
    'validation and two disposal failures retain each stack in release order',
    () async {
      final order = <String>[];
      final machine = _RecordingLease(() {
        order.add('machine');
        return Future.error(outer_error, outer_stack);
      });
      final user = _RecordingLease(() {
        order.add('user');
        return Future.error(inner_error, inner_stack);
      });

      try {
        await run_with_ownership_rollback(
          machine,
          () => run_with_ownership_rollback<void>(
            user,
            () => Error.throwWithStackTrace(validation_error, validation_stack),
          ),
        );
        fail('Expected validation to fail.');
      } on OwnershipDisposalException catch (outer) {
        final inner = outer.operation_error as OwnershipDisposalException;
        expect(inner.operation_error, same(validation_error));
        expect(inner.operation_stack.toString(), validation_stack.toString());
        expect(inner.disposal_error, same(inner_error));
        expect(inner.disposal_stack.toString(), inner_stack.toString());
        expect(outer.operation_stack.toString(), isNotEmpty);
        expect(outer.disposal_error, same(outer_error));
        expect(outer.disposal_stack.toString(), outer_stack.toString());
      }
      expect(order, ['user', 'machine']);
      expect(user.releases, 1);
      expect(machine.releases, 1);
    },
  );

  test('successful validation leaves disposal to the caller', () async {
    final lease = _RecordingLease(() async {});
    final acquired = await run_with_ownership_rollback(lease, () => lease);
    expect(acquired, same(lease));
    expect(lease.releases, 0);
    await lease.release();
    expect(lease.releases, 1);
  });
}

/// Records each disposal attempt while delegating its result to the test.
final class _RecordingLease implements HostOwnershipLease {
  _RecordingLease(this._dispose);

  final Future<void> Function() _dispose;
  int releases = 0;

  @override
  Future<void> release() {
    releases++;
    return _dispose();
  }
}
