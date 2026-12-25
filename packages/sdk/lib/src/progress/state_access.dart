import 'package:rudra_progress/rudra_progress.dart';

import '../state/rudra_state.dart';

/// Feature-owned typed progress selectors for composite application state.
///
/// Example:
/// ```dart
/// const progress = ProgressState(execution: null);
/// final state = RudraState(
///   required_slices: [ProgressState.key],
///   slices: [StateSliceBinding(key: ProgressState.key, value: progress)],
/// );
///
/// assert(state.progress.execution == null);
/// ```
extension ProgressStateAccess on RudraState {
  /// Returns the required progress contribution.
  ///
  /// Throws [StateError] when this application-state composition does not
  /// contain the progress domain.
  ProgressState get progress => require_slice(ProgressState.key);
}
