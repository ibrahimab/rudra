part of 'telemetry.dart';

/// One bounded mailbox. Only its drain invokes user stream callbacks.
final class _LiveObservation<T extends TelemetryRecord> {
  _LiveObservation(this._owner) {
    _stream = StreamController<T>(
      sync: true,
      onListen: _listen,
      onResume: _schedule,
      onCancel: _cancel,
    );
  }

  final Telemetry _owner;
  final _pending = Queue<T>();
  late final StreamController<T> _stream;
  final _hooks = <EventSubscription>[];
  bool _scheduled = false;
  bool _ending = false;
  Object? _error;
  Stream<T> get stream => _stream.stream;
  bool accepts(TelemetryRecordType type) => type is TelemetryRecordType<T>;

  void _listen() {
    if (_owner._closed) {
      close();
      return;
    }
    _owner._listeners.add(this);
    for (final output in _owner._outputs.values) {
      if (accepts(output.type)) _hooks.add(output.listen(_receive));
    }
    _owner._refresh();
  }

  void _receive(TelemetryRecord record) {
    if (_pending.length >= _owner.observer_capacity) {
      fail(TelemetryOverflow(_owner.observer_capacity));
      return;
    }
    _pending.add(record as T);
    _schedule();
  }

  void _schedule() {
    if (_scheduled || _stream.isPaused || _stream.isClosed) return;
    if (_pending.isEmpty && !_ending) return;
    _scheduled = true;
    scheduleMicrotask(() {
      // Bound the drain even when a listener itself records another model.
      final count = _pending.length;
      for (
        var i = 0;
        i < count && _pending.isNotEmpty && !_stream.isPaused;
        i++
      ) {
        _stream.add(_pending.removeFirst());
      }
      _scheduled = false;
      if (_ending && _pending.isEmpty) {
        if (_error case final error?) _stream.addError(error);
        _stream.close();
      } else {
        _schedule();
      }
    });
  }

  void _detach() {
    for (final hook in _hooks) {
      hook.cancel();
    }
    _hooks.clear();
    _owner._refresh();
    _owner._listeners.remove(this);
  }

  void _cancel() {
    _detach();
    _pending.clear();
  }

  void fail(Object error) {
    if (_ending) return;
    _ending = true;
    _error = error;
    _detach();
    _schedule();
  }

  void close() {
    _cancel();
    _ending = true;
    // At most a done signal remains queued in a paused subscription.
    if (!_scheduled && !_stream.isClosed) scheduleMicrotask(_stream.close);
  }
}
