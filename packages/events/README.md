# rudra_events

Pure Dart event delivery. Resolve the declared type outside the producer loop.

```dart
final events = EventRegistry();
final messages = events.publisher<String>();
final handle = events.subscribe<String>(print);
messages.publish('ready');
handle.cancel();
events.dispose();
```

Borrow `EventPublishers` or `EventSubscriptions` for narrower interfaces.
Publishers remain live across empty intervals. Callbacks run synchronously
in registration order. Each registration has its own idempotent handle.
Cancellation skips pending calls. Additions see the next call, including
depth-first nested calls. Synchronous failures are isolated. Disposal
revokes delivery and prevents further acquisition.

Import `package:rudra_events/rudra_state.dart` for replaying and coalescing
latest values. Use an awaited pipeline for mandatory work. See
[ADR 0010](../../docs/decisions/0010-typed-publication-and-observation.md).
