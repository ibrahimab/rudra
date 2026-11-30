import 'dart:async';

import 'package:rudra_host/src/plugins/service/lifecycle/service_operation_lifetime.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies acquisition ordering and mandatory operation disposal.
void main() {
  test('acquires in order and releases in reverse order', () async {
    final events = <String>[];

    final lifetime = ServiceOperationLifetime([
      () async {
        events.add('machine.acquire');

        return _Lease(() async {
          events.add('machine.release');
        });
      },
      () async {
        events.add('service.acquire');

        return _Lease(() async {
          events.add('service.release');
        });
      },
    ]);

    final result = await lifetime.run(() async {
      events.add('operation');

      return 42;
    });

    expect(result, 42);

    expect(events, [
      'machine.acquire',
      'service.acquire',
      'operation',
      'service.release',
      'machine.release',
    ]);
  });

  test('releases ownership after unsuccessful operation execution', () async {
    final events = <String>[];
    final failure = StateError('Operation failed');

    final lifetime = ServiceOperationLifetime([
      () async => _Lease(() async {
        events.add('release');
      }),
    ]);

    await expectLater(
      lifetime.run<void>(() async {
        events.add('operation');

        throw failure;
      }),
      throwsA(same(failure)),
    );

    expect(events, ['operation', 'release']);
  });

  test('releases earlier ownership after later acquisition fails', () async {
    final events = <String>[];
    final failure = StateError('Acquisition failed');

    final lifetime = ServiceOperationLifetime([
      () async => _Lease(() async {
        events.add('machine.release');
      }),
      () async {
        events.add('service.acquire');

        throw failure;
      },
    ]);

    await expectLater(
      lifetime.run<void>(() async {
        fail('The operation must not execute.');
      }),
      throwsA(same(failure)),
    );

    expect(events, ['service.acquire', 'machine.release']);
  });

  test('preserves simultaneous operation and disposal failures', () async {
    final operation_failure = StateError('Native operation failed');
    final disposal_failure = StateError('Native disposal failed');

    final lifetime = ServiceOperationLifetime([
      () async => _Lease(() async {
        throw disposal_failure;
      }),
    ]);

    await expectLater(
      lifetime.run<void>(() async {
        throw operation_failure;
      }),
      throwsA(
        isA<ServiceOperationDisposalException>()
            .having(
              (error) => error.operation_error,
              'operation failure',
              same(operation_failure),
            )
            .having(
              (error) => error.disposal_error,
              'disposal failure',
              same(disposal_failure),
            ),
      ),
    );
  });

  test('outer ownership is released after inner disposal failure', () async {
    final events = <String>[];
    final failure = StateError('Inner disposal failed');

    final lifetime = ServiceOperationLifetime([
      () async => _Lease(() async {
        events.add('outer.release');
      }),
      () async => _Lease(() async {
        events.add('inner.release');

        throw failure;
      }),
    ]);

    await expectLater(lifetime.run<void>(() async {}), throwsA(same(failure)));

    expect(events, ['inner.release', 'outer.release']);
  });

  test('does not complete before mandatory disposal completes', () async {
    final release_started = Completer<void>();
    final allow_release = Completer<void>();

    var completed = false;

    final lifetime = ServiceOperationLifetime([
      () async => _Lease(() async {
        release_started.complete();

        await allow_release.future;
      }),
    ]);

    final execution = lifetime.run(() async => 42).then((result) {
      completed = true;

      return result;
    });

    await release_started.future;

    expect(completed, isFalse);

    allow_release.complete();

    expect(await execution, 42);
    expect(completed, isTrue);
  });
}

/// Isolated ownership lease with substituted disposal.
final class _Lease implements HostOwnershipLease {
  /// Creates a lease using [release].
  const _Lease(this._release);

  /// Substituted ownership disposal responsibility.
  final Future<void> Function() _release;

  /// Executes the substituted disposal responsibility.
  @override
  Future<void> release() => _release();
}
