# rudra_events

Resolve a publisher before entering a producer loop. A call to `publish`
accepts the immutable value by reference. An idle sequence starts on a later
event-loop turn. An active drain can process recursive publications in
the same turn after their publisher returns. There is no replay.

```dart
final events = EventRegistry();
final messages = events.publisher<String>();
final handle = events.subscribe<String>(print);
messages.publish('ready');
handle.cancel();
events.retire();
await handle.done;
await events.done;
```

Borrow `EventPublishers` or `EventSubscriptions` for narrower interfaces.
Publishers remain live across empty intervals. Each registration has its own
FIFO and idempotent handle. A callback can return a future. Its next invocation
waits for settlement, including after an isolated error. Unrelated consumers
can advance. Share one `EventSequence` only for registrations that require
relative publication order, even across scopes.

```dart
final sequence = EventSequence();
final entries = events.subscribe<int>(print, sequence: sequence);
final issues = events.subscribe<String>(print, sequence: sequence);
events.publisher<int>().publish(7);
events.publisher<String>().publish('partial');
await sequence.drain();
entries.cancel();
issues.cancel();
```

* `drain()` captures a prefix on a handle, sequence or registry. Later
  publications remain eligible. Scheduled sequence actions have their own
  futures. Observe those errors at the scheduling call.
* `cancel()` stops one registration and preserves its prefix. Registry
  `retire()` and `dispose()` stop all admission. A borrowed publisher becomes
  inert. Await `done` from outside the consumer when completion matters.
  Self-cancellation is safe. Awaiting your own completion would form a cycle.
* `discard()` and registry `abort()` explicitly remove pending work, including
  after retirement. They return counts. Running callbacks remain responsible
  for their own completion. Check `lost`, `on_loss` and the registry diagnostic
  sink for discards and failed admission. Callback failures reach the sink
  separately. There is no automatic retry.
* `subscribe_batches<T>` accepts contiguous, unmodifiable lists with variable
  lengths. A consumer can return a future from a bulk write or worker. Local
  callbacks share an isolate and cannot preempt synchronous CPU work. See the
  [worker probe](../../observation_backlog_benchmark.dart) for a VM example.
  Never send native resources or assume object identity survives transfer.

Pending segments are memory-backed and shared until their last reader
releases them. No lag threshold discards data. Finite storage and process
termination limit this transient guarantee. Import
`package:rudra_events/rudra_state.dart` for coalescing latest values. Use an
awaited pipeline for mandatory work. See [ADR 0010](../../docs/decisions/0010-typed-publication-and-observation.md).
