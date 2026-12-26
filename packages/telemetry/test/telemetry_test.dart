import 'dart:async';
import 'dart:io';

import 'package:rudra_events/rudra_events.dart';
import 'package:rudra_telemetry/rudra_telemetry.dart';
import 'package:rudra_telemetry/rudra_telemetry_io.dart';
import 'package:test/test.dart';

final class _Count implements TelemetryRecord {
  const _Count(this.value);
  final int value;
}

final class _Label implements TelemetryRecord {}

void main() {
  late EventRegistry events;
  late EventPublisher<int> publish;
  late TelemetryRegistration registration;
  late Telemetry telemetry;
  late int mapped;
  late int labels;

  setUp(() {
    events = EventRegistry();
    publish = events.publisher<int>();
    mapped = labels = 0;
    registration = TelemetryRegistration()
      ..add(
        TelemetryMapper<int, _Count>('a', (n) {
          mapped++;
          return n == 0 ? [] : [_Count(n), _Count(n + 1)];
        }),
      )
      ..add(
        TelemetryMapper<int, _Label>('b', (_) {
          labels++;
          return [_Label()];
        }),
      )
      ..add(TelemetryMapper<int, _Count>('c', (n) => [_Count(-n)]));
    telemetry = Telemetry(events: events, registration: registration);
  });
  test(
    'narrowing is monotonic and releases projections without losing the prefix',
    () async {
      final capture = telemetry.reporter();
      publish.publish(1);
      capture.restrict_to({_Label});
      publish.publish(2);
      capture.restrict_to({_Label, _Count});
      publish.publish(3);
      await telemetry.drain();
      expect(mapped, 1);
      expect(labels, 3);
      expect((await capture.report()).records<_Count>(), hasLength(3));
      expect((await capture.report()).records<_Label>(), hasLength(3));
    },
  );

  tearDown(() async {
    await telemetry.dispose();
    events.dispose();
  });

  test('listening drives precise demand and cancellation removes it', () async {
    final stream = telemetry.observe<_Count>();
    expect(publish.has_subscribers, isFalse);
    publish.publish(1);
    expect(mapped, 0);
    final counts = <int>[];
    final delivered = Completer<void>();
    final listener = stream.listen((event) {
      counts.add(event.value);
      if (counts.length == 3) delivered.complete();
    });
    events.publisher<num>().publish(7);
    publish.publish(4);
    await delivered.future;
    expect(counts, [4, 5, -4]);
    expect(labels, 0);
    await listener.cancel();
    expect(publish.has_subscribers, isFalse);
  });

  test(
    'frozen bindings, independent windows, ordered many and immutable queries',
    () async {
      final extra = TelemetryMapper<int, _Label>('later', (n) => [_Label()]);
      registration.add(extra);
      expect(() => registration.add(extra), throwsStateError);
      final first = telemetry.reporter();
      publish.publish(0);
      final other = telemetry.reporter();
      publish.publish(1);
      final report = await first.report();
      expect(await first.report(), same(report));
      publish.publish(2);
      final last = await other.report();
      expect(mapped, 3);
      expect(report.records<_Label>(), hasLength(2));
      expect(report.records<_Count>().map((r) => r.value), [0, 1, 2, -1]);
      expect(last.records<_Count>().map((r) => r.value), [1, 2, -1, 2, 3, -2]);
      expect(report.entries.last, same(last.entries[3]));
      expect(report.entries.clear, throwsUnsupportedError);
      expect(report.failures.clear, throwsUnsupportedError);
      expect(publish.has_subscribers, isFalse);
    },
  );

  test(
    'first omitted record stops mapping and signals bounded prefix',
    () async {
      final capture = telemetry.reporter(capacity: 1);
      publish
        ..publish(1)
        ..publish(2);
      await telemetry.drain();
      expect(publish.has_subscribers, isFalse);
      expect(mapped, 1);
      expect(labels, 0);
      final report = await capture.report();
      expect(report.entries, hasLength(1));
      expect(report.failures, {TelemetryFailure.capacity});
      final empty = telemetry.reporter(capacity: 0);
      publish.publish(2);
      expect((await empty.report()).is_complete, isFalse);
    },
  );

  test('paused live delivery survives lag and collector disposal', () async {
    final slow = <int>[];
    final done = Completer<void>();
    final capture = telemetry.reporter();
    final subscription = telemetry.observe<_Count>().listen(
      (n) => slow.add(n.value),
      onDone: done.complete,
    )..pause();
    for (var n = 1; n <= 200; n++) {
      publish.publish(n);
    }
    final report = await capture.report();
    expect(report.is_complete, isTrue);
    await telemetry.dispose();
    expect(slow, isEmpty);
    subscription.resume();
    await done.future;
    expect(slow, [
      for (var n = 1; n <= 200; n++) ...[n, n + 1, -n],
    ]);
  });

  test(
    'window cut freezes audience and orders local and remote input',
    () async {
      final first = telemetry.reporter();
      publish.publish(1);
      telemetry.receive(const _Count(42), execution_id: 'remote');
      publish.publish(2);
      final cut = first.report();
      expect(first.report(), same(cut));
      final next = telemetry.reporter();
      publish.publish(3);
      expect(mapped, 0);
      final prefix = await cut;
      expect(prefix.records<_Count>().map((r) => r.value), [
        1,
        2,
        -1,
        42,
        2,
        3,
        -2,
      ]);
      expect(prefix.records<_Count>(execution_id: 'remote').single.value, 42);
      expect((await next.report()).records<_Count>().map((r) => r.value), [
        3,
        4,
        -3,
      ]);
    },
  );

  test('forced input discard marks affected reporting windows', () async {
    final window = telemetry.reporter();
    publish.publish(1);
    expect(events.abort(), 1);
    final report = await window.report();
    expect(report.failures, {TelemetryFailure.delivery});
    expect(report.entries, isEmpty);
  });

  test(
    'mapper loss preserves prefix and later mappers, unrelated window survives',
    () async {
      final source = Telemetry(
        events: events,
        registration: TelemetryRegistration()
          ..add(
            TelemetryMapper<int, _Count>('bad', (n) sync* {
              yield _Count(n);
              throw StateError('iterator');
            }),
          )
          ..add(TelemetryMapper<int, _Label>('next', (_) => [_Label()])),
        on_failure: (_, _) => throw Exception(),
      );
      final all = source.reporter();
      final only = source.reporter(
        types: [const TelemetryRecordType<_Label>()],
      );
      publish.publish(1);
      expect((await all.report()).entries, hasLength(2));
      expect((await all.report()).failures, {TelemetryFailure.mapping});
      expect((await only.report()).is_complete, isTrue);
      await source.dispose();
    },
  );

  test(
    'storage failure, cancellation and repeated disposal revoke demand',
    () async {
      final broken = telemetry.reporter(storage: (_, _, _) => _Broken());
      publish.publish(1);
      expect((await broken.report()).failures, {TelemetryFailure.storage});
      final active = telemetry.reporter();
      await telemetry.dispose();
      await telemetry.dispose();
      expect((await active.report()).failures, {TelemetryFailure.cancelled});
      expect(telemetry.reporter, throwsStateError);
      expect(publish.has_subscribers, isFalse);
    },
  );

  test(
    'archive round trip preserves loss and refuses overflow and overwrite',
    () async {
      final path = await Directory.systemTemp.createTemp('rudra-report-');
      addTearDown(() => path.delete(recursive: true));
      final file = File('${path.path}/report.json');
      final capture = telemetry.reporter(capacity: 1);
      publish.publish(5);
      final report = await capture.report();
      TelemetryArchive archive(int budget) => TelemetryArchive(
        maximum_bytes: budget,
        encode: (record) => (record as _Count).value,
        decode: (value) => _Count(value as int),
      );
      await expectLater(archive(1).save(report, file), throwsStateError);
      final store = archive(1024);
      await store.save(report, file);
      final restored = await store.read(file);
      expect(restored.id, report.id);
      expect(restored.records<_Count>().single.value, 5);
      expect(restored.failures, report.failures);
      await expectLater(
        store.save(report, file),
        throwsA(isA<FileSystemException>()),
      );
      await expectLater(archive(1).read(file), throwsFormatException);
    },
  );
}

final class _Broken implements TelemetryCaptureStorage {
  @override
  bool try_append(TelemetryEntry entry) => throw StateError('append');
  @override
  List<TelemetryEntry> finish({
    required DateTime ended_at,
    required Duration elapsed,
    required Set<TelemetryFailure> failures,
  }) => throw StateError('finish');
}
