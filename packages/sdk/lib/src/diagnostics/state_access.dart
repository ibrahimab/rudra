import 'package:rudra_diagnostics/rudra_diagnostics.dart';

import '../state/rudra_state.dart';

/// Provides typed access to inspection diagnostic contributions.
extension InspectionDiagnosticsStateAccess on RudraState {
  /// Returns the established inspection diagnostics contribution.
  ///
  /// Throws [StateError] when this domain is absent from composition.
  InspectionDiagnosticsState get inspection_diagnostics =>
      require_slice(InspectionDiagnosticsState.key);
}
