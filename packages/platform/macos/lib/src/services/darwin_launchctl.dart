import 'dart:async';
import 'dart:io';

import '../identity/darwin_directory_services.dart';
import '../identity/darwin_identity.dart';

/// Provides explicit access to a user-scoped macOS launchd service.
///
/// Each instance targets one graphical login domain and one native
/// service label.
///
/// Construction performs no native operations.
///
/// Native command results are returned without interpreting their
/// exit statuses or diagnostic output. Consumers must establish
/// the meaning of each result before performing subsequent operations.
///
/// Mutation requires execution under the managed non-root identity.
/// Administrator execution may inspect other user domains, but must
/// not use this capability to mutate their services.
///
/// This capability does not own service configuration, application
/// readiness, workflow persistence or process supervision policy.
///
/// Example:
/// ```dart
/// final launchctl = DarwinLaunchctl(
///   uid: macos_effective_uid(),
///   label: 'nl.ingeniousdev.rudra.host',
/// );
///
/// final result = await launchctl.inspect_service();
/// print(result.exitCode);
/// ```
final class DarwinLaunchctl {
  /// Creates an inactive native service capability.
  ///
  /// [uid] identifies the managed graphical login domain.
  /// [label] identifies the native service within that domain.
  ///
  /// [run] optionally substitutes native process execution.
  /// [effective_uid] optionally substitutes effective identity resolution.
  ///
  /// Throws [ArgumentError] for an invalid native identity or label.
  DarwinLaunchctl({
    required this.uid,
    required this.label,
    DarwinProcessRunner? run,
    int Function()? effective_uid,
  }) : _run = run ?? _run_native,
       _effective_uid = effective_uid ?? macos_effective_uid {
    if (uid <= 0 || uid > _maximum_uid) {
      throw ArgumentError.value(
        uid,
        'uid',
        'Expected a non-root native user identifier.',
      );
    }

    if (_label_pattern.firstMatch(label)?.group(0) != label) {
      throw ArgumentError.value(
        label,
        'label',
        'Expected an unambiguous native service label.',
      );
    }
  }

  /// Native identity whose graphical login domain is managed.
  final int uid;

  /// Native service label within the managed domain.
  final String label;

  /// Executes native commands with explicitly supplied arguments.
  final DarwinProcessRunner _run;

  /// Resolves the current effective operating-system identity.
  final int Function() _effective_uid;

  /// Native administrator identity.
  static const _administrator_uid = 0;

  /// Maximum supported native UID, excluding the reserved uid_t value.
  static const _maximum_uid = 0xfffffffe;

  /// Absolute pathname of the native launchctl executable.
  static const _executable = '/bin/launchctl';

  /// Supported unambiguous service label syntax.
  ///
  /// Domain separators, command options, whitespace and control
  /// characters are prohibited.
  static final _label_pattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.-]*$');

  /// Native graphical login domain associated with [uid].
  String get domain_target => 'gui/$uid';

  /// Fully qualified native service target.
  String get service_target => '$domain_target/$label';

  /// Inspects the managed graphical login domain.
  ///
  /// Returns the original native process result.
  /// An unsuccessful exit status does not establish domain absence.
  Future<ProcessResult> inspect_domain() {
    return _execute(['print', domain_target]);
  }

  /// Inspects the managed native service.
  ///
  /// Returns the original native process result.
  /// Diagnostic output is not treated as a stable programmatic API.
  Future<ProcessResult> inspect_service() {
    return _execute(['print', service_target]);
  }

  /// Inspects native activation policy overrides for the managed domain.
  ///
  /// Returns the original native process result.
  /// Consumers must identify the exact managed service label when
  /// interpreting the returned observations.
  Future<ProcessResult> inspect_disabled() {
    return _execute(['print-disabled', domain_target]);
  }

  /// Registers a native service using [configuration_path].
  ///
  /// The caller must previously validate that the path identifies
  /// a trusted regular configuration file for this service.
  ///
  /// Native registration may trigger process execution according
  /// to the supplied service configuration.
  ///
  /// Returns the original native process result.
  /// Throws [ArgumentError] for an invalid configuration pathname.
  Future<ProcessResult> bootstrap(String configuration_path) async {
    if (!configuration_path.startsWith('/') ||
        !configuration_path.endsWith('.plist') ||
        configuration_path.contains('\u0000') ||
        configuration_path.contains('\n') ||
        configuration_path.contains('\r')) {
      throw ArgumentError.value(
        configuration_path,
        'configuration_path',
        'Expected an absolute property list pathname.',
      );
    }

    return _execute([
      'bootstrap',
      domain_target,
      configuration_path,
    ], mutation: true);
  }

  /// Removes the managed native service registration.
  ///
  /// Native unregistration may terminate an executing process.
  /// The caller owns validation of shutdown and removal prerequisites.
  ///
  /// Only the fully qualified service target is supplied.
  /// The surrounding graphical login domain is never removed.
  ///
  /// Returns the original native process result.
  Future<ProcessResult> bootout() {
    return _execute(['bootout', service_target], mutation: true);
  }

  /// Requests execution of the registered native service.
  ///
  /// Requests the native process identifier on successful activation.
  /// Does not request replacement of an already-running process.
  ///
  /// Returns the original native process result. Successful activation
  /// does not establish application readiness.
  Future<ProcessResult> kickstart() {
    return _execute(['kickstart', '-p', service_target], mutation: true);
  }

  /// Requests graceful termination of the managed native process.
  ///
  /// Sends SIGTERM through launchd rather than addressing an arbitrary
  /// process identifier.
  ///
  /// Does not request forced termination or confirm process disposal.
  ///
  /// Returns the original native process result.
  Future<ProcessResult> terminate() {
    return _execute(['kill', 'SIGTERM', service_target], mutation: true);
  }

  /// Permits native activation of the managed service.
  ///
  /// Does not explicitly register or start the service.
  ///
  /// Returns the original native process result.
  Future<ProcessResult> enable() {
    return _execute(['enable', service_target], mutation: true);
  }

  /// Prevents subsequent native activation of the managed service.
  ///
  /// Does not explicitly terminate or unregister the service.
  ///
  /// Returns the original native process result.
  Future<ProcessResult> disable() {
    return _execute(['disable', service_target], mutation: true);
  }

  /// Executes launchctl with the supplied [arguments].
  ///
  /// [mutation] identifies an operation requiring execution under
  /// the managed non-root identity.
  ///
  /// Read-only inspection additionally permits administrator
  /// execution. Native authorization still applies.
  ///
  /// Returns the original process result, including unsuccessful
  /// exit statuses and diagnostic output.
  ///
  /// Throws [StateError] when the calling identity is incompatible
  /// with the requested operation.
  ///
  /// Native process creation and execution failures propagate.
  Future<ProcessResult> _execute(
    List<String> arguments, {
    bool mutation = false,
  }) async {
    final current_uid = _effective_uid();

    // Administrative provisioning and user-scoped service management
    // have deliberately different authorization boundaries.
    final can_inspect = current_uid == uid || current_uid == _administrator_uid;

    final can_mutate = current_uid == uid;

    if (!can_inspect || (mutation && !can_mutate)) {
      throw StateError(
        'Effective UID $current_uid cannot perform the requested '
        'launchctl operation for $service_target.',
      );
    }

    return _run(_executable, arguments);
  }
}

/// Maximum execution time permitted for one native launchctl command.
const _native_command_timeout = Duration(seconds: 15);

/// Executes native [executable] with explicit [arguments].
///
/// Returns the completed process result without interpreting its
/// exit status or diagnostic output.
///
/// Throws [UnsupportedError] outside macOS.
///
/// If the command exceeds its execution deadline, terminates only
/// the launchctl subprocess and waits for its disposal.
///
/// A timed-out mutating command may already have modified native
/// service resources. No rollback or repeated command is attempted.
///
/// Native process creation, execution and disposal failures propagate.
Future<ProcessResult> _run_native(
  String executable,
  List<String> arguments,
) async {
  if (!Platform.isMacOS) {
    throw UnsupportedError('Darwin launchctl requires macOS.');
  }

  final process = await Process.start(
    executable,
    arguments,
    runInShell: false,
    environment: const {'LC_ALL': 'C'},
  );

  // Drain both streams concurrently so native command execution
  // cannot block on an unread diagnostic pipe.
  final completion = Future.wait<Object>([
    process.exitCode,
    process.stdout.transform(systemEncoding.decoder).join(),
    process.stderr.transform(systemEncoding.decoder).join(),
  ]);

  try {
    // The deadline covers subprocess completion and both diagnostic
    // streams rather than successful process creation alone.
    final result = await completion.timeout(_native_command_timeout);

    return ProcessResult(
      process.pid,
      result[0] as int,
      result[1] as String,
      result[2] as String,
    );
  } on TimeoutException {
    // This Process instance identifies launchctl, not the service
    // process whose lifecycle launchctl may have requested.
    process.kill(ProcessSignal.sigkill);

    // A timeout does not confirm subprocess disposal. Wait for the
    // native command and its diagnostic streams to complete before
    // allowing the enclosing service operation to release ownership.
    await completion;

    throw ProcessException(
      executable,
      arguments,
      'Native command exceeded its execution deadline. '
      'Native service changes may have partially completed.',
    );
  }
}
