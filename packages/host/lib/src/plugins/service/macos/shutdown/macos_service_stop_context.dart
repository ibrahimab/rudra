import 'dart:io';

import '../native/macos_service_observation.dart';

/// Immutable evidence exchanged during managed shutdown.
///
/// [observed] retains the latest native service observation.
///
/// [termination_result] retains the successful native SIGTERM
/// request when one was necessary during this operation.
typedef MacOsServiceStopContext = ({
  MacOsServiceObservation observed,
  ProcessResult? termination_result,
});
