import 'dart:async';

import 'package:rudra_sdk/rudra_sdk.dart';

import '../../../core/rendering/renderer.dart';
import 'telemetry_presenter.dart';
import 'telemetry_view_model.dart';

/// Owns reactive presentation for one telemetry execution.
///
/// Authoritative state acceptance and frontend rendering are independent.
/// Rendering retains the latest accepted telemetry and optional diagnostic
/// snapshots. Terminal presentation waits for finalized correlated diagnostics
/// when the composition includes that domain.
///
/// Slow output does not accumulate pending frames. Terminal rendering
/// takes priority over subsequent animation.
///
/// The sequence below illustrates terminal state arriving while an active
/// frame is still awaiting output acknowledgment:
///
/// ```text
/// State source       Presentation          Renderer
///      |                  |                   |
///      |-- active ------->|                   |
///      |                  |-- render active ->|
///      |                  |                   |
///      |-- updated ------>|                   |
///      |                  | retain latest     |
///      |-- terminal ----->|                   |
///      |                  | retain terminal   |
///      |                  | stop animation    |
///      |                  |                   |
///      |                  |<-- acknowledged --|
///      |                  | release frame     |
///      |                  |-- render final -->|
///      |                  |<-- acknowledged --|
///      |                  |                   |
///      |                  | complete terminal |
///      |                  | presentation      |
/// ```
///
/// Intermediate active frames are not queued. The terminal snapshot
/// remains retained until its rendering operation has been acknowledged.
///
/// `sdk` is a connected RudraSdk observing an execution through its terminal
/// state.
///
/// Example:
/// ```dart
/// final renderer = BareTelemetryRenderer(output: stdout);
/// final presentation = TelemetryPresentation(
///   renderer: renderer,
///   release: renderer.close,
/// );
/// try {
///   await presentation.start(sdk.observe_state());
///   await presentation.wait_for_terminal();
/// } finally {
///   await presentation.close();
/// }
/// ```
final class TelemetryPresentation {
  /// Creates a telemetry presentation lifecycle.
  ///
  /// [renderer] receives prepared presentation models.
  /// [presenter] optionally replaces the default presenter.
  /// [flush] optionally acknowledges buffered output.
  /// [release] optionally releases renderer-owned terminal resources.
  /// [frame_interval] controls independent rendering cadence.
  /// [periodic_timer] optionally supplies deterministic timer construction.
  ///
  /// Throws [ArgumentError] for a nonpositive rendering interval.
  /// Construction performs no observation or terminal writes.
  TelemetryPresentation({
    required Renderer<TelemetryViewModel> renderer,
    TelemetryPresenter? presenter,
    Future<void> Function()? flush,
    void Function()? release,
    this.frame_interval = default_frame_interval,
    Timer Function(Duration, void Function(Timer))? periodic_timer,
  }) : _renderer = renderer,
       _presenter = presenter ?? const TelemetryPresenter(),
       _flush = flush,
       _release = release,
       _periodic_timer = periodic_timer ?? Timer.periodic {
    if (frame_interval <= Duration.zero) {
      throw ArgumentError.value(frame_interval, 'frame_interval');
    }

    // Lifecycle failures can occur before callers begin awaiting their
    // completion futures. Retain the failures without creating an
    // unhandled asynchronous error in the meantime.
    _ready.future.ignore();
    _terminal.future.ignore();
  }

  /// Default rendering interval, equivalent to 12.5 frames per second.
  static const default_frame_interval = Duration(milliseconds: 80);

  /// Positive time between animation ticks, 80 ms by default. Faster ticks
  /// advance animation more often but slow output can skip frames. The first
  /// active and terminal frame requests bypass the cadence.
  final Duration frame_interval;

  /// Rendering backend borrowed for this presentation lifecycle.
  final Renderer<TelemetryViewModel> _renderer;

  /// Presentation data preparation capability.
  final TelemetryPresenter _presenter;

  /// Optional buffered output acknowledgment operation.
  final Future<void> Function()? _flush;

  /// Optional terminal resource release operation.
  final void Function()? _release;

  /// Timer construction capability.
  final Timer Function(Duration, void Function(Timer)) _periodic_timer;

  /// Completion of initial authoritative state acceptance.
  final Completer<void> _ready = Completer<void>();

  /// Completion of acknowledged terminal presentation.
  final Completer<void> _terminal = Completer<void>();

  /// Owned composite observation subscription.
  StreamSubscription<RudraState>? _subscription;

  /// Latest accepted execution snapshot.
  ExecutionProgressSnapshot? _latest;

  /// Latest accepted diagnostics for the same execution, if available.
  InspectionDiagnosticsSnapshot? _latest_diagnostics;

  /// Independent frontend animation timer.
  Timer? _timer;

  /// Frontend-owned nonnegative animation step index.
  int _phase = 0;

  /// Outstanding frame rendering and output acknowledgment.
  Future<void>? _rendering;

  /// First presentation or authoritative observation failure.
  Object? _failure;

  /// Whether initial presentation observation has started.
  bool _started = false;

  /// Whether presentation shutdown has begun.
  bool _closed = false;

  /// Retained asynchronous shutdown operation.
  Future<void>? _closing;

  /// Begins consuming authoritative composite [states].
  ///
  /// Returns after the first valid telemetry slice has been accepted.
  /// Established empty telemetry state satisfies initial readiness.
  ///
  /// Throws [StateError] for repeated startup or startup after closure.
  Future<void> start(Stream<RudraState> states) {
    _require_startable();

    _started = true;

    _subscribe(states);

    return _ready.future;
  }

  /// Waits for the terminal snapshot’s frame and optional output flush.
  ///
  /// An observation, render, or flush error completes the pending wait with that
  /// failure. Closing before terminal output completes ends the pending wait
  /// with [StateError]. Cancellation and execution failure can themselves be
  /// terminal values rendered successfully.
  Future<void> wait_for_terminal() => _terminal.future;

  /// Releases observation, animation and terminal presentation resources.
  ///
  /// Does not terminate authoritative telemetry or request cancellation
  /// of the underlying execution.
  ///
  /// Repeated calls return the same disposal operation.
  Future<void> close() {
    return _closing ??= _close();
  }

  /// Requires that this presentation can establish initial observation.
  ///
  /// A presentation instance owns exactly one observation lifecycle.
  void _require_startable() {
    if (_started || _closed) {
      throw StateError('Telemetry presentation cannot be started.');
    }
  }

  /// Establishes owned observation of authoritative composite [states].
  ///
  /// Subscription initialization failures and unexpected stream
  /// termination invalidate this presentation lifecycle.
  void _subscribe(Stream<RudraState> states) {
    try {
      _subscription = states.listen(
        _accept,
        onError: _fail,
        onDone: _observation_ended,
      );
    } catch (error, stack_trace) {
      _fail(error, stack_trace);
    }
  }

  /// Handles unexpected completion of authoritative state observation.
  void _observation_ended() {
    _fail(
      StateError('Authoritative telemetry observation ended.'),
      StackTrace.current,
    );
  }

  /// Accepts the latest authoritative composite [state].
  ///
  /// Retains correlated telemetry and optional diagnostic contributions.
  /// Rendering is independently scheduled outside the observation callback.
  void _accept(RudraState state) {
    if (!_is_operational()) {
      return;
    }

    try {
      final snapshot = state.progress.execution;
      final diagnostic_state = state.slice(InspectionDiagnosticsState.key);
      final diagnostics = diagnostic_state?.execution;

      _establish_readiness();

      // An established empty domain satisfies initial readiness,
      // but does not yet supply execution measurements to render.
      if (snapshot == null) {
        return;
      }

      _require_same_execution(snapshot);
      if (diagnostics != null &&
          diagnostics.execution_id != snapshot.execution_id) {
        throw StateError('Telemetry and diagnostics identities differ.');
      }

      // Composite state may temporarily combine different sampling points.
      // Do not acknowledge terminal activity before diagnostics finalize.
      if (!_can_accept_terminal(snapshot, diagnostic_state)) {
        return;
      }

      _latest_diagnostics = diagnostics;
      _accept_snapshot(snapshot);
    } catch (error, stack_trace) {
      _fail(error, stack_trace);
    }
  }

  /// Determines whether [snapshot] can be presented with [diagnostic_state].
  ///
  /// Active frames and telemetry-only compositions do not wait. A normal
  /// terminal outcome requires finalized, reconciled diagnostics. A failed
  /// execution may have stopped between observation consumers.
  bool _can_accept_terminal(
    ExecutionProgressSnapshot snapshot,
    InspectionDiagnosticsState? diagnostic_state,
  ) {
    if (snapshot.is_active || diagnostic_state == null) {
      return true;
    }

    final diagnostics = diagnostic_state.execution;
    if (diagnostics == null || !diagnostics.is_final) {
      return false;
    }

    if (snapshot.status != ExecutionProgressStatus.failed &&
        diagnostics.total_issues != snapshot.inspection_issues) {
      throw StateError('Final telemetry and diagnostic counts differ.');
    }

    return true;
  }

  /// Completes initial readiness after valid slice acceptance.
  void _establish_readiness() {
    if (!_ready.isCompleted) {
      _ready.complete();
    }
  }

  /// Retains [snapshot] and updates the rendering lifecycle.
  ///
  /// Throws [StateError] if the snapshot belongs to another execution.
  void _accept_snapshot(ExecutionProgressSnapshot snapshot) {
    _require_same_execution(snapshot);

    // Replacing the latest snapshot bounds retained presentation
    // state, regardless of how quickly authoritative updates arrive.
    _latest = snapshot;

    if (snapshot.is_active) {
      _ensure_animation();

      return;
    }

    // Terminal snapshots bypass ordinary animation pacing. If another
    // frame is outstanding, its release schedules the terminal frame.
    _stop_animation();

    _request_frame();
  }

  /// Requires [snapshot] to belong to the retained execution.
  ///
  /// A presentation instance cannot silently switch between executions.
  void _require_same_execution(ExecutionProgressSnapshot snapshot) {
    final previous = _latest;

    if (previous != null && previous.execution_id != snapshot.execution_id) {
      throw StateError('Telemetry execution changed during presentation.');
    }
  }

  /// Starts independent animation if it is not already running.
  void _ensure_animation() {
    // Subsequent authoritative updates replace the retained snapshot.
    // They must not restart the animation timer or change its cadence.
    if (_timer != null) {
      return;
    }

    _timer = _periodic_timer(frame_interval, (_) => _advance_animation());

    // Render initial activity immediately instead of waiting for a tick.
    _request_frame();
  }

  /// Advances presentation-only animation and requests the next frame.
  void _advance_animation() {
    // A timer callback may have been admitted before lifecycle
    // termination. Never advance or render after presentation ends.
    if (!_is_operational() || _latest?.is_active != true) {
      return;
    }

    _phase++;

    _request_frame();
  }

  /// Determines whether the presentation may continue operating.
  ///
  /// Evaluating this predicate does not mutate lifecycle state.
  bool _is_operational() {
    // Closing prohibits new work because observation and renderer
    // resources are being released.
    if (_closed) {
      return false;
    }

    // Failed presentation cannot safely resume without establishing
    // a new lifecycle.
    if (_failure != null) {
      return false;
    }

    // Acknowledged terminal output completes this presentation.
    return !_terminal.isCompleted;
  }

  /// Determines whether authoritative measurements are available.
  bool _has_renderable_snapshot() => _latest != null;

  /// Determines whether an admitted rendering operation remains outstanding.
  bool _has_pending_render() => _rendering != null;

  /// Determines whether an additional rendering operation may be admitted.
  ///
  /// Admission requires an operational lifecycle, available measurements
  /// and no previously admitted rendering operation.
  bool _can_schedule_frame() {
    return _is_operational() &&
        _has_renderable_snapshot() &&
        !_has_pending_render();
  }

  /// Determines whether an already admitted frame may still execute.
  ///
  /// Does not check the rendering reservation because an admitted
  /// operation already owns that reservation.
  bool _can_execute_frame() {
    return _is_operational() && _has_renderable_snapshot();
  }

  /// Determines whether retained terminal measurements require rendering.
  bool _has_terminal_snapshot() {
    return _latest?.status.is_terminal == true;
  }

  /// Requests one frame without accumulating pending rendering work.
  void _request_frame() {
    // Slow output must not accumulate queued frames. The retained latest
    // snapshot will be used when another frame can be admitted.
    if (!_can_schedule_frame()) {
      return;
    }

    // Reserve rendering before invoking frontend code. Deferral also
    // keeps rendering outside authoritative observation callbacks.
    _rendering = Future<void>.microtask(_render_latest_frame);
  }

  /// Executes one previously admitted rendering operation.
  ///
  /// Rendering failures invalidate presentation, not SDK execution state.
  Future<void> _render_latest_frame() async {
    try {
      // Presentation may have terminated after scheduling this frame.
      if (!_can_execute_frame()) {
        return;
      }

      // Capture the exact snapshot represented by this admitted frame.
      // Later updates may replace _latest while output is acknowledged.
      final snapshot = _latest!;

      final diagnostics = _latest_diagnostics;

      await _render_snapshot(snapshot, diagnostics);

      _acknowledge_terminal_frame(snapshot);
    } catch (error, stack_trace) {
      _fail(error, stack_trace);
    } finally {
      _release_frame();
    }
  }

  /// Presents and renders [snapshot] and its correlated [diagnostics].
  ///
  /// Returns after any buffered terminal output has been acknowledged.
  Future<void> _render_snapshot(
    ExecutionProgressSnapshot snapshot,
    InspectionDiagnosticsSnapshot? diagnostics,
  ) async {
    final view_model = _presenter.present(
      snapshot,
      diagnostics: diagnostics,
      diagnostics_are_sampled: (diagnostics?.omitted ?? 0) > 0,
      animation_phase: _phase,
    );

    _renderer.render(view_model);

    await _flush?.call();
  }

  /// Completes terminal presentation when [snapshot] has been acknowledged.
  void _acknowledge_terminal_frame(ExecutionProgressSnapshot snapshot) {
    // The rendered snapshot, not the current _latest value, determines
    // whether terminal output was actually delivered.
    if (snapshot.is_active) {
      return;
    }

    // Observation may have failed or closure may have begun while
    // the renderer was awaiting acknowledgment.
    if (!_terminal.isCompleted) {
      _terminal.complete();
    }
  }

  /// Releases the current rendering reservation.
  ///
  /// Immediately requests terminal rendering when the latest snapshot
  /// became terminal during an outstanding active frame.
  void _release_frame() {
    _rendering = null;

    // Animation has already stopped for terminal state. Without this
    // explicit request, no future timer tick would render the final frame.
    if (_has_terminal_snapshot()) {
      _request_frame();
    }
  }

  /// Retains the first presentation or authoritative observation [error].
  ///
  /// [stack_trace] preserves the failure diagnostics.
  /// No underlying SDK execution state is mutated.
  void _fail(Object error, StackTrace stack_trace) {
    // Preserve the first failure. Later termination callbacks must
    // not replace its original diagnostic evidence.
    if (_closed || _failure != null) {
      return;
    }

    _failure = error;

    _stop_animation();

    _complete_pending_failures(error, stack_trace);
  }

  /// Completes outstanding lifecycle futures with [error] and [stack_trace].
  ///
  /// Previously established successful or failed outcomes remain unchanged.
  void _complete_pending_failures(Object error, StackTrace stack_trace) {
    if (!_ready.isCompleted) {
      _ready.completeError(error, stack_trace);
    }

    if (!_terminal.isCompleted) {
      _terminal.completeError(error, stack_trace);
    }
  }

  /// Stops independent frontend animation.
  ///
  /// Repeated calls have no additional effect.
  void _stop_animation() {
    _timer?.cancel();
    _timer = null;
  }

  /// Terminates unresolved lifecycle futures during explicit closure.
  void _complete_closed_lifecycle() {
    // Closing before readiness or terminal delivery must settle
    // outstanding waiters rather than leave them waiting indefinitely.
    if (!_ready.isCompleted) {
      _ready.completeError(
        StateError('Telemetry presentation closed before readiness.'),
      );
    }

    if (!_terminal.isCompleted) {
      _terminal.completeError(
        StateError('Telemetry presentation closed before terminal output.'),
      );
    }
  }

  /// Closes presentation and drains resources in dependency order.
  Future<void> _close() async {
    // Prohibit new observation and frame admission synchronously,
    // before waiting for any asynchronous resource disposal.
    _closed = true;

    _stop_animation();

    _complete_closed_lifecycle();

    await _drain_resources();
  }

  /// Releases observation, outstanding rendering and renderer resources.
  ///
  /// Finally blocks ensure downstream resources are released even if
  /// an earlier cancellation or acknowledgment operation fails.
  Future<void> _drain_resources() async {
    try {
      await _subscription?.cancel();
    } finally {
      try {
        // An admitted frame must settle before its renderer-owned
        // terminal region can be released.
        await _rendering;
      } finally {
        await _release_renderer();
      }
    }
  }

  /// Releases renderer-owned resources and acknowledges cleanup output.
  Future<void> _release_renderer() async {
    _release?.call();

    await _flush?.call();
  }
}
