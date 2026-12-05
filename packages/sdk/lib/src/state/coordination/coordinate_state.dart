import 'dart:async';

/// Coordinates one immutable composite snapshot from explicitly bound domains.
///
/// [compose] binds every required domain and returns a synchronous constructor
/// that selects the current values. Each domain supplies its own validated,
/// immutable snapshots in authoritative order, beginning with an initial
/// value. A domain with asynchronous restoration must discard any results
/// superseded by newer evidence before emitting them.
///
/// Each subscription starts independent coordination. The first snapshot
/// uses the latest value received from every domain. Thereafter one source
/// event replaces only its own value, and the composite reflects callback
/// order on this isolate. The retained values can refer to different points
/// in time. There is no cross-domain transaction.
///
/// A source error, unexpected completion or composition failure terminates
/// the stream with an error. Cancellation prevents further composition and
/// awaits cancellation of every owned input. The consumer owns the domain
/// resources and keeps them available until cancellation completes.
///
/// Consume this feed continuously and put delivery backpressure at the
/// publication boundary. Sources control how often they produce snapshots.
///
/// Example:
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final snapshots = coordinate_state<int>((inputs) {
///     final health = inputs.retain(
///       domain: 'example.health',
///       observe: () => Stream<int>.value(1),
///     );
///     return health;
///   }); // returns: Stream<int>
///   assert(await snapshots.first == 1); // expected: true
/// }
/// ```
Stream<S> coordinate_state<S extends Object>(
  S Function() Function(StateInputs inputs) compose,
) {
  return Stream<S>.multi((controller) {
    final subscriptions = <StreamSubscription<Object>>[];
    var active = true;
    var started = false;
    var ready_domains = 0;
    Future<void>? stopping;

    // Disable admission synchronously. Defer cancellation until any source
    // currently being attached has returned its subscription.
    Future<void> stop() {
      active = false;
      return stopping ??= Future<void>.microtask(() async {
        await Future.wait<void>([
          for (final subscription in subscriptions)
            Future<void>.sync(subscription.cancel),
        ]);
      });
    }

    // Report the first failure immediately so publication can invalidate its
    // generation while cancellation drains outstanding domain work.
    void fail(Object error, StackTrace stack_trace) {
      if (!active) return;

      final drained = stop();
      controller.addErrorSync(error, stack_trace);
      unawaited(
        drained.then<void>(
          (_) => controller.closeSync(),
          onError: (Object error, StackTrace stack_trace) {
            controller.addErrorSync(error, stack_trace);
            controller.closeSync();
          },
        ),
      );
    }

    final inputs = StateInputs._();
    controller.onCancel = stop;

    try {
      final snapshot = compose(inputs);
      inputs._seal();

      // Only construct a snapshot after every required input has supplied a
      // value. Later changes reuse the values retained by every other input.
      void publish() {
        if (!active || !started || ready_domains != inputs._bindings.length) {
          return;
        }

        try {
          // Hand off in callback order so a source can acknowledge a
          // reconciled value after its synchronous publication.
          controller.addSync(snapshot());
        } catch (error, stack_trace) {
          fail(error, stack_trace);
        }
      }

      for (final bind in inputs._bindings) {
        if (!active) break;

        subscriptions.add(
          bind((first_value) {
            if (!active) return;
            if (first_value) ready_domains++;
            publish();
          }, fail),
        );
      }

      started = true;
      publish();
    } catch (error, stack_trace) {
      fail(error, stack_trace);
    }
  });
}

/// Binds typed state inputs during one synchronous composition.
///
/// Each binding retains a single value and exposes it through a typed
/// selector. Selectors are captured explicitly by the composite constructor.
/// The constructor is invoked only when every selector has a value.
///
/// ```dart
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   final states = coordinate_state<int>((inputs) {
///     final read = inputs.retain(
///       domain: 'example.count',
///       observe: () => Stream.value(2),
///     );
///     return read;
///   }); // returns: Stream<int>
///   assert(await states.first == 2); // expected: true
/// }
/// ```
final class StateInputs {
  /// Creates the initially empty input set owned by [coordinate_state].
  StateInputs._();

  /// Subscription factories in explicit composition order.
  final List<
    StreamSubscription<Object> Function(
      void Function(bool first_value) changed,
      void Function(Object error, StackTrace stack_trace) fail,
    )
  >
  _bindings = [];

  /// Whether binding has finished and observation can begin.
  bool _sealed = false;

  /// Binds the domain identified by [domain] to the supplied [observe] factory.
  ///
  /// Returns a selector for the latest accepted [T]. The factory is called
  /// once per coordination subscription. It must return a feed beginning
  /// with validated initial state and remain open for the owner's lifetime.
  /// [domain] identifies the source in termination diagnostics.
  ///
  /// Throws [StateError] when binding after composition or calling the
  /// selector before the source has emitted.
  T Function() retain<T extends Object>({
    required String domain,
    required Stream<T> Function() observe,
  }) {
    if (_sealed) {
      throw StateError('State inputs must be bound during composition.');
    }

    T? value;
    _bindings.add(
      (changed, fail) => observe().listen(
        (next) {
          final first_value = value == null;
          value = next;
          changed(first_value);
        },
        onError: fail,
        onDone: () => fail(
          StateError('Authoritative state source ended: $domain.'),
          StackTrace.current,
        ),
      ),
    );

    return () =>
        value ?? (throw StateError('State source is not ready: $domain.'));
  }

  /// Finishes binding and requires at least one source for this lifecycle.
  ///
  /// Throws [StateError] if the composition did not bind any domain.
  void _seal() {
    _sealed = true;
    if (_bindings.isEmpty) {
      throw StateError('Authoritative state requires at least one source.');
    }
  }
}
