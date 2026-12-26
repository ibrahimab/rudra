import 'package:rudra_events/rudra_events.dart';

typedef Consumer<T> = void Function(T observation);

const observation_count = 4311309;
const warmup_count = 3;
const benchmark_count = 5;

/// Represents a successful filesystem inspection.
final class FilesystemEntry {
  const FilesystemEntry(this.size);

  final int size;
}

/// Represents a failed filesystem inspection.
final class InspectionIssue {
  const InspectionIssue(this.code);

  final int code;
}

/// Performs measurable work without retaining observations.
final class Accumulator {
  int count = 0;
  int total = 0;

  void consume_entry(FilesystemEntry entry) {
    count++;
    total += entry.size;
  }

  void consume_issue(InspectionIssue issue) {
    count++;
    total += issue.code;
  }
}

/// Composes consumers into a single synchronous callback.
///
/// Represents the existing direct composition approach.
Consumer<T> compose_consumers<T>(List<Consumer<T>> consumers) {
  final composition = List<Consumer<T>>.unmodifiable(consumers);

  return (observation) {
    for (var index = 0; index < composition.length; index++) {
      composition[index](observation);
    }
  };
}

/// Dispatches events by checking every registered subscriber.
///
/// Represents the runtime filtering approach.
final class FilteredDispatcher {
  final List<Consumer<Object>> _subscribers = [];

  /// Registers a subscriber with runtime type filtering.
  void subscribe<T extends Object>(Consumer<T> consumer) {
    _subscribers.add((event) {
      if (event is T) {
        consumer(event);
      }
    });
  }

  /// Visits every subscriber for each published event.
  void publish<T extends Object>(T event) {
    for (var index = 0; index < _subscribers.length; index++) {
      _subscribers[index](event);
    }
  }
}

/// Dispatches events using their generic type as a registry key.
///
/// Only subscribers registered for the published type are visited.
final class TypedDispatcher {
  final Map<Type, Object> _subscriptions = {};

  /// Registers a subscriber under its exact generic type.
  void subscribe<T extends Object>(Consumer<T> consumer) {
    final subscribers = _subscriptions.putIfAbsent(
      T,
      () => <Consumer<T>>[],
    ) as List<Consumer<T>>;

    subscribers.add(consumer);
  }

  /// Publishes an event exclusively to matching subscribers.
  void publish<T extends Object>(T event) {
    final subscribers = _subscriptions[T] as List<Consumer<T>>?;

    if (subscribers == null) {
      return;
    }

    for (var index = 0; index < subscribers.length; index++) {
      subscribers[index](event);
    }
  }
}

/// Owns the live subscriptions for one exact event type.
///
/// Publishers retain this channel rather than repeatedly
/// resolving subscriptions through the dispatcher.
final class EventChannel<T extends Object> {
  final List<Consumer<T>> _subscribers = [];

  /// Registers a subscriber and returns its cancellation callback.
  ///
  /// Example:
  /// ```dart
  /// final cancel = channel.subscribe(consumer);
  /// cancel();
  /// ```
  void Function() subscribe(Consumer<T> consumer) {
    _subscribers.add(consumer);

    return () {
      _subscribers.remove(consumer);
    };
  }

  /// Delivers an event directly to matching subscribers.
  ///
  /// No registry lookup or runtime type filtering is required.
  void publish(T event) {
    for (var index = 0; index < _subscribers.length; index++) {
      _subscribers[index](event);
    }
  }
}

/// Resolves typed publication channels outside the hot path.
///
/// Each event type owns exactly one live channel.
final class ChannelDispatcher {
  final Map<Type, Object> _channels = {};

  /// Resolves or creates the channel for an exact event type.
  ///
  /// Example:
  /// ```dart
  /// final entries = dispatcher.publisher<FilesystemEntry>();
  /// entries.publish(entry);
  /// ```
  EventChannel<T> publisher<T extends Object>() {
    return _channels.putIfAbsent(T, () => EventChannel<T>()) as EventChannel<T>;
  }

  /// Registers a subscriber with its corresponding typed channel.
  ///
  /// Returns a callback that cancels the subscription.
  void Function() subscribe<T extends Object>(Consumer<T> consumer) {
    return publisher<T>().subscribe(consumer);
  }
}

/// Identifies the dispatch implementation being measured.
enum DispatchStrategy { direct, filtered, typed, channel, production }

/// Defines the subscriber composition for a benchmark.
final class BenchmarkScenario {
  const BenchmarkScenario({required this.matching, required this.unrelated});

  final int matching;
  final int unrelated;
}

/// Creates and executes an isolated dispatch benchmark.
///
/// Subscriber registration and result validation are excluded
/// from the measured interval.
Future<({double producer, double total})> benchmark(
  DispatchStrategy strategy,
  BenchmarkScenario scenario,
) async {
  const entry = FilesystemEntry(4096);

  final matching = List.generate(scenario.matching, (_) => Accumulator());

  final unrelated = List.generate(scenario.unrelated, (_) => Accumulator());

  EventRegistry? registry;
  final Consumer<FilesystemEntry> publish;

  switch (strategy) {
    case DispatchStrategy.direct:
      publish = compose_consumers<FilesystemEntry>(
        matching.map((item) => item.consume_entry).toList(),
      );

    case DispatchStrategy.filtered:
      final dispatcher = FilteredDispatcher();

      for (final accumulator in matching) {
        dispatcher.subscribe<FilesystemEntry>(accumulator.consume_entry);
      }

      for (final accumulator in unrelated) {
        dispatcher.subscribe<InspectionIssue>(accumulator.consume_issue);
      }

      publish = dispatcher.publish<FilesystemEntry>;

    case DispatchStrategy.typed:
      final dispatcher = TypedDispatcher();

      for (final accumulator in matching) {
        dispatcher.subscribe<FilesystemEntry>(accumulator.consume_entry);
      }

      for (final accumulator in unrelated) {
        dispatcher.subscribe<InspectionIssue>(accumulator.consume_issue);
      }

      publish = dispatcher.publish<FilesystemEntry>;

    case DispatchStrategy.production:
      final events = registry = EventRegistry();
      final channel = events.publisher<FilesystemEntry>();
      for (final item in matching) {
        events.subscribe<FilesystemEntry>(item.consume_entry);
      }
      for (final item in unrelated) {
        events.subscribe<InspectionIssue>(item.consume_issue);
      }
      publish = channel.publish;

    case DispatchStrategy.channel:
      final dispatcher = ChannelDispatcher();

      // Resolve the publisher before registering any subscribers.
      // Subsequent subscriptions must remain visible to it.
      final publisher = dispatcher.publisher<FilesystemEntry>();

      for (final accumulator in matching) {
        dispatcher.subscribe<FilesystemEntry>(accumulator.consume_entry);
      }

      for (final accumulator in unrelated) {
        dispatcher.subscribe<InspectionIssue>(accumulator.consume_issue);
      }

      publish = publisher.publish;
  }

  final stopwatch = Stopwatch()..start();

  for (var index = 0; index < observation_count; index++) {
    publish(entry);
  }

  final producer = stopwatch.elapsedMicroseconds;
  if (registry != null) {
    registry.retire();
    await registry.done;
  }
  stopwatch.stop();

  // Every matching subscriber must receive every observation.
  for (final accumulator in matching) {
    if (accumulator.count != observation_count ||
        accumulator.total != observation_count * entry.size) {
      throw StateError('Matching subscriber result is invalid.');
    }
  }

  // Unrelated subscribers must never consume filesystem entries.
  for (final accumulator in unrelated) {
    if (accumulator.count != 0 || accumulator.total != 0) {
      throw StateError('Unrelated subscriber received an event.');
    }
  }

  return (
    producer: producer / 1000,
    total: stopwatch.elapsedMicroseconds / 1000,
  );
}

/// Executes warmup and measured runs for a dispatch strategy.
Future<void> run_benchmark(
  DispatchStrategy strategy,
  BenchmarkScenario scenario,
) async {
  final production = <double>[];
  final drain = <double>[];
  final total = <double>[];
  for (var index = 0; index < warmup_count + benchmark_count; index++) {
    final result = await benchmark(strategy, scenario);
    if (index >= warmup_count) {
      production.add(result.producer);
      drain.add(result.total - result.producer);
      total.add(result.total);
    }
  }
  double median(List<double> values) => (values..sort())[values.length ~/ 2];
  print('  ${strategy.name.toUpperCase()}');
  print('    Consumer calls: ${observation_count * scenario.matching}');
  print('    Producer median: ${median(production).toStringAsFixed(3)} ms');
  print('    Post-producer median: ${median(drain).toStringAsFixed(3)} ms');
  print('    Total median: ${median(total).toStringAsFixed(3)} ms');
  print('    Total range: ${total.first}–${total.last} ms');
  print('');
}

/// Verifies that resolved publishers observe subscription changes.
void verify_channel_lifecycle() {
  final dispatcher = ChannelDispatcher();
  final publisher = dispatcher.publisher<FilesystemEntry>();
  final accumulator = Accumulator();

  const entry = FilesystemEntry(4096);

  // Publishing without subscribers must have no effect.
  publisher.publish(entry);

  if (accumulator.count != 0) {
    throw StateError('Unexpected initial delivery.');
  }

  // Register after the publisher has already been resolved.
  final cancel = dispatcher.subscribe<FilesystemEntry>(
    accumulator.consume_entry,
  );

  publisher.publish(entry);

  if (accumulator.count != 1) {
    throw StateError('Late subscription was not delivered.');
  }

  // Cancellation must affect the existing publisher.
  cancel();

  publisher.publish(entry);

  if (accumulator.count != 1) {
    throw StateError('Cancelled subscription received an event.');
  }

  // The registry must preserve channel identity.
  if (!identical(publisher, dispatcher.publisher<FilesystemEntry>())) {
    throw StateError('Publisher channel identity changed.');
  }

  // Register again to verify that the empty channel remains usable.
  final cancel_again = dispatcher.subscribe<FilesystemEntry>(
    accumulator.consume_entry,
  );

  publisher.publish(entry);

  if (accumulator.count != 2) {
    throw StateError('Resubscription was not delivered.');
  }

  cancel_again();

  print('CHANNEL LIFECYCLE: PASSED');
  print('');
}

Future<void> verify_production_lifecycle() async {
  final registry = EventRegistry();
  final channel = registry.publisher<int>();
  var calls = 0;
  channel.publish(0);
  for (var index = 0; index < 2; index++) {
    final registration = registry.subscribe<int>((_) {
      calls++;
    });
    channel.publish(index);
    registration.cancel();
    await registration.done;
    channel.publish(index);
  }
  if (calls != 2 || !identical(channel, registry.publisher<int>())) {
    throw StateError('Production lifecycle failed.');
  }
  registry.dispose();
  print('PRODUCTION LIFECYCLE: PASSED');
}

Future<void> main(List<String> arguments) async {
  await verify_production_lifecycle();
  verify_channel_lifecycle();

  const scenarios = [
    BenchmarkScenario(matching: 0, unrelated: 0),
    BenchmarkScenario(matching: 1, unrelated: 0),
    BenchmarkScenario(matching: 4, unrelated: 0),
    BenchmarkScenario(matching: 32, unrelated: 0),
    BenchmarkScenario(matching: 0, unrelated: 32),
    BenchmarkScenario(matching: 1, unrelated: 31),
    BenchmarkScenario(matching: 2, unrelated: 30),
    BenchmarkScenario(matching: 4, unrelated: 28),
    BenchmarkScenario(matching: 4, unrelated: 128),
  ];

  print('TYPED OBSERVATION DISPATCH BENCHMARK');
  print('Observations: $observation_count');
  print('Warmup runs: $warmup_count');
  print('Measured runs: $benchmark_count');
  print('');

  for (final scenario in scenarios) {
    print('SCENARIO');
    print('Matching subscribers: ${scenario.matching}');
    print('Unrelated subscribers: ${scenario.unrelated}');
    print('');

    for (final strategy in DispatchStrategy.values) {
      if (arguments.isEmpty || arguments.contains(strategy.name)) {
        await run_benchmark(strategy, scenario);
      }
    }
  }
}
