import 'dart:io';

import '../native/macos_service_observation.dart';

/// Immutable evidence exchanged during managed shutdown.
///
/// [observed] retains the most recent native service observation
/// obtained during this operation.
///
/// [termination_result] retains the successful native SIGTERM
/// request when one was necessary during this operation.
///
/// Successful termination requests do not establish process
/// termination. Subsequent observation must confirm inactivity.
///
/// Example:
/// ```dart
/// final MacOsServiceStopContext context = (
///   observed: await observer.observe(),
///   termination_result: null,
/// );
/// ```
typedef MacOsServiceStopContext = ({
  MacOsServiceObservation observed,
  ProcessResult? termination_result,
});
