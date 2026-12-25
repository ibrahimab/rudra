import 'dart:async';

/// Ordered collection of immutable values required by one operation.
///
/// The source awaits each [collect] before advancing. There is no queue,
/// retention, projection or loss policy. A synchronous composition stays
/// synchronous. Failures propagate unchanged and prohibit successful sealing.
///
/// ```dart
/// final inputs = RequiredCollection<int>([print]);
/// await inputs.collect(3);
/// inputs.seal();
/// ```
final class RequiredCollection<T extends Object> {
  /// Freezes [consumers] in processing order. Their owner finalizes them
  /// only after the source completed and [seal] succeeded.
  RequiredCollection(Iterable<FutureOr<void> Function(T)> consumers)
    : _consumers = List.unmodifiable(consumers);

  final List<FutureOr<void> Function(T)> _consumers;
  bool _busy = false;
  bool _closed = false;

  /// Supplies [value] by reference and returns completion of every consumer.
  /// Throws [StateError] on overlap, reentry or use after failure or sealing.
  FutureOr<void> collect(T value) {
    _require_idle();
    _busy = true;
    try {
      for (var index = 0; index < _consumers.length; index++) {
        final completion = _consumers[index](value);
        if (completion is Future<void>) {
          return _resume(completion, index + 1, value);
        }
      }
      _busy = false;
    } catch (_) {
      _closed = true;
      _busy = false;
      rethrow;
    }
  }

  Future<void> _resume(Future<void> pending, int next_index, T value) async {
    try {
      await pending;
      for (var index = next_index; index < _consumers.length; index++) {
        final completion = _consumers[index](value);
        if (completion is Future<void>) await completion;
      }
    } catch (_) {
      _closed = true;
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Closes admission once the source has drained. Throws [StateError] if
  /// processing failed, is still pending, or has already been sealed.
  void seal() {
    _require_idle();
    _closed = true;
  }

  void _require_idle() {
    if (_closed) throw StateError('Required collection is closed.');
    if (_busy) throw StateError('Required collection is in progress.');
  }
}
