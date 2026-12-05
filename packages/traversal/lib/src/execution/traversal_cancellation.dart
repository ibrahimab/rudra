/// Cooperative cancellation signal for one traversal execution.
///
/// Requesting cancellation does not itself release resources.
/// Successful cancellation is confirmed by the traversal
/// execution only after resource disposal.
///
/// Example:
/// ```dart
/// import 'package:rudra_traversal/rudra_traversal.dart';
///
/// void main() {
///   final cancellation = TraversalCancellation(); // returns: TraversalCancellation
///
///   cancellation.request();
///   assert(cancellation.is_requested); // expected: true
/// }
/// ```
final class TraversalCancellation {
  /// Creates an initially inactive cancellation signal.
  TraversalCancellation();

  /// Whether cancellation has been requested.
  bool _requested = false;

  /// Reports whether cancellation has been requested.
  bool get is_requested => _requested;

  /// Requests cooperative cancellation.
  ///
  /// Repeated requests have no additional effect.
  void request() {
    _requested = true;
  }
}
