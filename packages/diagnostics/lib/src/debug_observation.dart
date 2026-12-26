import 'dart:async';

import 'package:rudra_events/rudra_events.dart';

/// Composition-owned optional debugging. Operational issue collection is
/// independent of this lifetime. Avoid exposing sensitive paths in logs.
///
/// ```dart
/// final debug = DebugObservation(events);
/// debug.listen<String>(print);
/// debug.dispose();
/// ```
final class DebugObservation {
  /// Borrows [events] without installing subscriptions.
  DebugObservation(this._events);
  final EventRegistry _events;
  final _subscriptions = <EventSubscription>[];
  bool _closed = false;

  /// Attaches an independent ordered [sink] only for facts of the declared [T].
  void listen<T extends Object>(FutureOr<void> Function(T) sink) {
    if (_closed) throw StateError('Debug observation is closed.');
    _subscriptions.add(_events.subscribe<T>(sink));
  }

  /// Stops debug admission. Accepted work drains independently.
  void dispose() {
    _closed = true;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
  }
}
