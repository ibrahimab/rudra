/// Isolates listener storage from delivery policy. Run as an AOT executable
/// alongside observation_benchmark.dart. These probes are benchmark controls
/// only. They deliberately omit cancellation, error and Future handling.
library;

import 'dart:async';

import 'observation_benchmark.dart'
    show
        Accumulator,
        FilesystemEntry,
        InspectionIssue,
        benchmark_count,
        warmup_count;

const _subscribers = 32;
const _publications = 800000;

typedef _Callback<T> = FutureOr<void> Function(T);

final class _Listener<T> {
  const _Listener(this.receive);
  final _Callback<T> receive;
}

typedef _Record<T> = ({_Callback<T> receive});

enum _Layout { mixed_class, mixed_record, immutable_class, immutable_record }

/// Keep four separate fields so AOT can infer each list's possible concrete
/// implementations independently. All start with the same constant empty list.
final class _Probe<T extends Object> {
  List<_Listener<T>> _mixed_class = const [];
  List<_Record<T>> _mixed_record = const [];
  List<_Listener<T>> _immutable_class = const [];
  List<_Record<T>> _immutable_record = const [];

  void add(_Callback<T> receive) {
    final listener = _Listener<T>(receive);
    final record = (receive: receive);
    _mixed_class = [..._mixed_class, listener];
    _mixed_record = [..._mixed_record, record];
    _immutable_class = List.unmodifiable([..._immutable_class, listener]);
    _immutable_record = List.unmodifiable([..._immutable_record, record]);
  }

  // Keep the four loops identical. Sharing a list parameter here could
  // reintroduce polymorphic indexing into the immutable controls.
  void mixed_class(T value) {
    final current = _mixed_class;
    for (var i = 0; i < current.length; i++) {
      current[i].receive(value);
    }
  }

  void mixed_record(T value) {
    final current = _mixed_record;
    for (var i = 0; i < current.length; i++) {
      current[i].receive(value);
    }
  }

  void immutable_class(T value) {
    final current = _immutable_class;
    for (var i = 0; i < current.length; i++) {
      current[i].receive(value);
    }
  }

  void immutable_record(T value) {
    final current = _immutable_record;
    for (var i = 0; i < current.length; i++) {
      current[i].receive(value);
    }
  }
}

int _measure(_Layout layout) {
  const entry = FilesystemEntry(4096);
  final matching = List.generate(_subscribers, (_) => Accumulator());
  final probe = _Probe<FilesystemEntry>();
  for (final item in matching) {
    probe.add(item.consume_entry);
  }
  final publish = switch (layout) {
    _Layout.mixed_class => probe.mixed_class,
    _Layout.mixed_record => probe.mixed_record,
    _Layout.immutable_class => probe.immutable_class,
    _Layout.immutable_record => probe.immutable_record,
  };

  final timer = Stopwatch()..start();
  for (var i = 0; i < _publications; i++) {
    publish(entry);
  }
  timer.stop();
  for (final item in matching) {
    if (item.count != _publications ||
        item.total != _publications * entry.size) {
      throw StateError('Incorrect callback delivery in ${layout.name}.');
    }
  }
  return timer.elapsedMicroseconds;
}

/// Rotates the order each round and reports median milliseconds per layout.
void main() {
  // Exercise a second typed target outside the timer. With only one possible
  // callback, the AOT compiler replaces closure calls with static calls.
  final issues = Accumulator();
  const issue = InspectionIssue(1);
  _Probe<InspectionIssue>()
    ..add(issues.consume_issue)
    ..mixed_class(issue)
    ..mixed_record(issue)
    ..immutable_class(issue)
    ..immutable_record(issue);
  if (issues.count != _Layout.values.length) {
    throw StateError('Incorrect issue delivery.');
  }

  const layouts = _Layout.values;
  final times = {for (final layout in layouts) layout: <int>[]};
  for (var round = 0; round < warmup_count + benchmark_count; round++) {
    for (var i = 0; i < layouts.length; i++) {
      final layout = layouts[(i + round) % layouts.length];
      final elapsed = _measure(layout);
      if (round >= warmup_count) times[layout]!.add(elapsed);
    }
  }
  print('$_publications publications, $_subscribers matching subscribers');
  for (final layout in layouts) {
    final samples = times[layout]!..sort();
    print('${layout.name} median ${samples[benchmark_count ~/ 2] / 1000} ms');
  }
}
