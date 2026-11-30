import 'dart:io';

import '../native/macos_service_observation.dart';

/// Immutable evidence exchanged by managed startup responsibilities.
///
/// [observed] retains the most recent native service observation
/// obtained during this operation.
///
/// The observation may precede a subsequently completed native
/// command. A successful command result does not implicitly update
/// the observed registration or execution condition.
///
/// [bootstrap_result] retains the actual successful registration
/// result when registration was performed during this operation.
///
/// [kickstart_result] retains the actual successful explicit
/// activation result when activation was requested.
///
/// Null command results indicate that the corresponding native
/// command was not performed by this operation.
///
/// Example:
/// ```dart
/// final MacOsServiceStartContext context = (
///   observed: await observer.observe(),
///   bootstrap_result: null,
///   kickstart_result: null,
/// );
/// ```
typedef MacOsServiceStartContext = ({
  MacOsServiceObservation observed,
  ProcessResult? bootstrap_result,
  ProcessResult? kickstart_result,
});
