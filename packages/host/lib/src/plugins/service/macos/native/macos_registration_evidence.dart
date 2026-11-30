/// Immutable observation of a native launchd registration.
///
/// [registered] distinguishes confirmed registration, confirmed
/// absence and an unknown native condition.
///
/// [running] describes observed process execution.
///
/// [pid] retains a recognized native process identifier when available.
/// It must not be used to signal a process directly.
///
/// [matches_configuration] describes whether recognized registration
/// evidence agrees with the canonical managed configuration.
///
/// These properties describe previously observed native evidence,
/// not an atomic or authenticated operating-system snapshot.
typedef MacOsRegistrationEvidence = ({
  bool? registered,
  bool? running,
  int? pid,
  bool? matches_configuration,
});
