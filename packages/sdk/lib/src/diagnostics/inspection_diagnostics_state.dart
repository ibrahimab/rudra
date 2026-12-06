import '../state/rudra_state.dart';
import '../state/slices/state_slice.dart';

import 'inspection_diagnostics_snapshot.dart';

/// Authoritative execution-local inspection diagnostic state.
///
/// An empty domain represents established diagnostic availability
/// before an execution begins. It is distinct from an absent slice.
///
/// Example:
/// ```dart
/// const diagnostics = InspectionDiagnosticsState(execution: null);
/// final state = RudraState(
///   required_slices: [InspectionDiagnosticsState.key],
///   slices: [
///     StateSliceBinding(
///       key: InspectionDiagnosticsState.key,
///       value: diagnostics,
///     ),
///   ],
/// );
///
/// assert(state.inspection_diagnostics.execution == null);
/// ```
final class InspectionDiagnosticsState extends StateSlice {
  /// Stable feature-owned diagnostic state identity.
  static final key = StateSliceKey<InspectionDiagnosticsState>(
    'rudra.application.inspection_diagnostics',
  );

  /// Creates diagnostic state with an optional [execution].
  ///
  /// Null represents established empty diagnostic state.
  const InspectionDiagnosticsState({required this.execution});

  /// Retained active or finalized diagnostic snapshot.
  final InspectionDiagnosticsSnapshot? execution;
}

/// Provides typed access to inspection diagnostic contributions.
extension InspectionDiagnosticsStateAccess on RudraState {
  /// Returns the established inspection diagnostics contribution.
  ///
  /// Throws [StateError] when this domain is absent from composition.
  InspectionDiagnosticsState get inspection_diagnostics =>
      require_slice(InspectionDiagnosticsState.key);
}
