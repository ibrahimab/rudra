part of 'telemetry.dart';

/// The collector sequence orders projections. Dart's asynchronous stream
/// owns paused delivery, so there is no second capacity-limited mailbox.
final class _LiveObservation<T extends TelemetryRecord> {
  _LiveObservation(this._owner) {
    _stream = StreamController<T>(onListen: _listen, onCancel: _detach);
  }

  final Telemetry _owner;
  late final StreamController<T> _stream;
  bool ended = false;
  Stream<T> get stream => _stream.stream;
  bool accepts(TelemetryRecordType type) => type is TelemetryRecordType<T>;

  void _listen() {
    if (_owner._closed) {
      close();
      return;
    }
    _owner._listeners.add(this);
    _owner._refresh();
  }

  void add(TelemetryRecord record) => _stream.add(record as T);

  void _detach() {
    if (ended) return;
    ended = true;
    _owner._listeners.remove(this);
    _owner._refresh();
  }

  void fail(Object error) {
    if (ended) return;
    _stream.addError(error);
    close();
  }

  void close() {
    _detach();
    // A paused reader owns its accepted records and terminal signal.
    _stream.close().ignore();
  }
}
