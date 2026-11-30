import 'dart:io';

import '../native/macos_service_observation.dart';

/// Immutable evidence exchanged by managed startup responsibilities.
///
/// [observed] retains the latest native service observation.
///
/// [bootstrap_result] retains the actual successful registration
/// result when registration was performed during this operation.
///
/// [kickstart_result] retains the actual successful explicit
/// activation result when activation was requested.
///
/// Null command results indicate that the corresponding native
/// command was not performed by this operation.
typedef MacOsServiceStartContext = ({
  MacOsServiceObservation observed,
  ProcessResult? bootstrap_result,
  ProcessResult? kickstart_result,
});
