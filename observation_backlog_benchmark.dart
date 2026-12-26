/// Run one workload per fresh process to isolate the VM's peak RSS.
/// See docs/observation-production-benchmarks.md for sizes and interpretation.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:rudra_sdk/rudra_sdk.dart';

import 'observation_benchmark.dart' show observation_count;

enum _Workload {
  shared,
  compact,
  separate,
  distinct,
  generate,
  mixed,
  slow,
  io,
  failures,
  discard,
  inlineCpu,
  workerCpu,
  copy,
  serialize,
  idle,
}

const _fanout = 32;
const _real_count = 250000;
const _small_count = 32768;
const _io_count = 1024;
const _batch = 256;
const _rounds = 4096;
// Reference sum for _small_count sequential seeds and _rounds steps.
const _cpu_checksum = 35191754047488;
const _failure_interval = 32;

FilesystemEntry _entry(int i) => FilesystemEntry(
  path: TargetPath(
    '/Volumes/workspace/src/features/module_${i ~/ 100}/assets/photo_$i.raw',
  ),
  kind: FilesystemEntryKind.regularFile,
  metadata: FilesystemMetadata(
    logical_size_bytes: i,
    allocated_size_bytes: ((i + 4095) ~/ 4096) * 4096,
    modified_at: DateTime.utc(2026, 12, 1).add(Duration(seconds: i)),
    identity: FilesystemIdentity(filesystem_id: 'disk-1', entry_id: '$i'),
  ),
);

int _compute(int seed) {
  var n = seed;
  for (var round = 0; round < _rounds; round++) {
    n = (n * 1664525 + 1013904223) & 0x7fffffff;
  }
  return n;
}

// Limit the captured graph to a batch of sendable domain models.
Future<int> _send(List<FilesystemEntry> batch, bool compute) => Isolate.run(() {
  var sum = 0;
  for (final entry in batch) {
    final n = entry.metadata.logical_size_bytes!;
    sum += compute ? _compute(n) : n;
  }
  return sum;
});

/// Compares identical ordered inputs, validating the entire consumed prefix.
/// [arguments] selects one workload. No host or target access is needed.
Future<void> main(List<String> arguments) async {
  final mode = _Workload.values.byName(arguments.single);
  final count = switch (mode) {
    _Workload.shared => observation_count,
    _Workload.compact ||
    _Workload.distinct ||
    _Workload.generate ||
    _Workload.separate => _real_count,
    _Workload.io => _io_count,
    _ => _small_count,
  };
  final fanout = switch (mode) {
    _Workload.shared ||
    _Workload.compact ||
    _Workload.separate ||
    _Workload.distinct => _fanout,
    _Workload.generate => 0,
    _ => 1,
  };
  final clock = Stopwatch();
  int now() => clock.elapsedMicroseconds;
  final initial = ProcessInfo.currentRss;
  var errors = 0;
  final events = EventRegistry(on_failure: (_, _) => errors++);
  final entries = events.publisher<FilesystemEntry>();
  final identical_entry = _entry(1);
  final separate = mode == _Workload.separate;
  final repeated =
      mode == _Workload.shared || mode == _Workload.compact || separate;
  final queues = <List<FilesystemEntry>>[];
  final counts = List.filled(fanout, 0);
  var started = -1;
  var completed = 0;
  var peak = 0;
  var fast = 0;
  var fast_end = 0;
  var sum = 0;
  var generated = 0;
  var batches = 0;
  final gate = Completer<void>();
  late EventSubscription handle;
  EventSubscription? fast_handle;
  final gated = mode == _Workload.slow || mode == _Workload.mixed;
  final yielding = switch (mode) {
    _Workload.inlineCpu ||
    _Workload.workerCpu ||
    _Workload.idle ||
    _Workload.copy ||
    _Workload.serialize ||
    _Workload.io => true,
    _ => false,
  };
  if (mode == _Workload.mixed) {
    fast_handle = events.subscribe<FilesystemEntry>((_) {
      if (++fast == count) fast_end = now();
    });
  }

  for (var index = 0; index < fanout; index++) {
    if (separate) {
      queues.add([]);
      continue;
    }
    if (mode == _Workload.copy || mode == _Workload.workerCpu) {
      events.subscribe_batches<FilesystemEntry>((batch) async {
        if (started == -1) started = now();
        batches++;
        for (final entry in batch) {
          if (entry.metadata.logical_size_bytes != counts[index]++) {
            throw StateError('Worker order mismatch.');
          }
        }
        sum += await _send(batch, mode == _Workload.workerCpu);
        completed += batch.length;
      });
      continue;
    }
    handle = events.subscribe<FilesystemEntry>((entry) {
      final i = counts[index]++;
      if (started == -1) started = now();
      final value = entry.metadata.logical_size_bytes!;
      if (repeated ? !identical(entry, identical_entry) : value != i) {
        throw StateError('Order or identity mismatch.');
      }
      if (gated && i == 0) {
        return gate.future.then((_) {
          completed++;
        });
      }
      if (mode == _Workload.io) {
        return File('pubspec.yaml').readAsBytes().then((bytes) {
          if (bytes.isEmpty) throw StateError('Empty I/O input.');
          completed++;
        });
      }
      if (mode == _Workload.inlineCpu) {
        sum += _compute(i);
      } else if (mode == _Workload.serialize) {
        final data = jsonEncode([
          entry.path.value,
          value,
          entry.metadata.identity!.entry_id,
          entry.metadata.allocated_size_bytes,
          entry.metadata.modified_at!.toIso8601String(),
        ]);
        sum += (jsonDecode(data) as List)[1] as int;
      }
      if (index == 0) completed++;
      if (mode == _Workload.failures && i % _failure_interval == 0) {
        throw StateError('Expected observer failure.');
      }
      if (mode == _Workload.discard && i == 0) handle.discard();
    });
  }

  clock.start();
  for (var i = 0; i < count; i++) {
    final entry = repeated ? identical_entry : _entry(i);
    if (separate) {
      for (final list in queues) {
        list.add(entry);
      }
    } else {
      entries.publish(entry);
    }
    if (!repeated) generated += entry.path.value.length;
    final pending = i + 1 - completed;
    if (pending > peak && fanout > 0) peak = pending;
    if (yielding && (i + 1) % _batch == 0) {
      await Future<void>.delayed(Duration.zero);
    }
  }
  final producer = now();
  final at_cut = ProcessInfo.currentRss;
  final retiring = now();
  events.retire();
  final retired = now();
  if (separate) {
    started = now();
    for (final (index, queue) in queues.indexed) {
      for (final item in queue) {
        if (identical(item, identical_entry)) counts[index]++;
      }
    }
  }
  if (gated) {
    // The slow consumer stays blocked until the independent reader has
    // finished, or for one event turn when there is no peer.
    if (mode == _Workload.mixed) {
      await fast_handle!.done;
    } else {
      await Future<void>.delayed(Duration.zero);
    }
    if (counts.single != 1) throw StateError('Concurrent slow callback.');
    gate.complete();
  }
  await events.done;
  final end = now();
  final discarded = mode == _Workload.discard ? count - 1 : 0;
  final expected_errors = mode == _Workload.failures
      ? count ~/ _failure_interval
      : discarded == 0
      ? 0
      : 1;
  if (counts.any((c) => c != count - discarded) ||
      errors != expected_errors ||
      events.lost != discarded ||
      (mode == _Workload.mixed && fast != count)) {
    throw StateError(
      'Delivery mismatch: $counts, $errors errors, ${events.lost} lost.',
    );
  }
  if ((mode == _Workload.copy || mode == _Workload.serialize) &&
      sum != count * (count - 1) ~/ 2)
    throw StateError('Bad round trip.');
  if ((mode == _Workload.inlineCpu || mode == _Workload.workerCpu) &&
      sum != _cpu_checksum) {
    throw StateError('CPU checksum mismatch.');
  }
  print(
    '${mode.name} n=$count x${fanout + (fast_handle == null ? 0 : 1)} producer=${producer / 1000} '
    'retire_us=${retired - retiring} processing=${started < 0 ? 0 : (end - started) / 1000} '
    'tail=${(end - producer) / 1000} total=${end / 1000} fast_end=${fast_end / 1000} '
    'peak_pending=$peak start_rss=$initial cut_rss=$at_cut peak_rss=${ProcessInfo.maxRss} '
    'errors=$errors lost=${events.lost} batches=$batches checksum=$sum paths=$generated',
  );
}
