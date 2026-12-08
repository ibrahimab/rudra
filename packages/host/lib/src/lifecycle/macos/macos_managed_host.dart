import 'dart:async';
import 'dart:io';

import 'package:rudra_communication/rudra_communication.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../plugins/service/macos/ownership/macos_host_execution_probe.dart';
import 'darwin_process_exit.dart';
import '../managed_host_messaging.dart';

/// Executes the managed host and observes the application's own lifecycle.
///
/// The service manager delegates independent launch to the managed host
/// capability and waits for authenticated readiness before reporting success.
///
/// Run this read-only probe on macOS as the intended host user.
///
/// Example:
/// ```dart
/// final host = MacOsManagedHost(macos_effective_uid());
/// final running = await host.is_owned();
/// ```
final class MacOsManagedHost {
  /// Configures the native ownership probe for the managed [uid].
  MacOsManagedHost(int uid) : _ownership = MacOsHostExecutionProbe(uid: uid);

  final MacOsHostExecutionProbe _ownership;

  static const _request_timeout = Duration(seconds: 2);
  static const _startup_timeout = Duration(seconds: 8);
  static const _shutdown_timeout = Duration(seconds: 10);
  static const _poll_interval = Duration(milliseconds: 100);

  /// Returns whether another process holds the validated host ownership lock.
  Future<bool> is_owned() => _ownership.is_owned();

  /// Waits for authenticated application readiness within [timeout].
  ///
  /// Only an absent native listener is retried. Protocol failures and
  /// an unresponsive listener produce a startup failure.
  Future<bool> wait_until_ready([Duration timeout = _startup_timeout]) async {
    final elapsed = Stopwatch()..start();
    do {
      final sdk = RudraSdk();
      try {
        await sdk.connect();
        await sdk.read_state().timeout(_request_timeout);
        return true;
      } on LocalHostUnavailableException {
        await Future<void>.delayed(_poll_interval);
      } finally {
        await sdk.close();
      }
    } while (elapsed.elapsed < timeout);
    return false;
  }

  /// Asks Launch Services to start the installed app as a managed host.
  ///
  /// The app launch establishes Rudra as the responsible application for
  /// macOS privacy decisions, independently of the initiating frontend.
  /// The caller still awaits authenticated readiness. [run] substitutes the
  /// native launch request in tests.
  Future<void> launch({DarwinProcessRunner? run}) async {
    final execute =
        run ??
        (executable, arguments) {
          return Process.run(
            executable,
            arguments,
            includeParentEnvironment: false,
            workingDirectory: '/',
          );
        };
    final result = await execute('/usr/bin/open', [
      '-n', // A CLI invocation of the same bundle may already be registered.
      '-g',
      '-j',
      '-a',
      MacOsResourceLayout.bundle_directory,
      '--args',
      '_host-run',
    ]);
    if (result.exitCode != 0) {
      final message =
          'Launch Services could not start Rudra (exit ${result.exitCode}).';
      final detail = result.stderr.toString().trim();
      throw StateError(detail.isEmpty ? message : '$message $detail');
    }
  }

  /// Requests shutdown on an authenticated session and confirms process exit.
  ///
  /// The host accepts the request only in a managed execution. The caller
  /// observes that exact process before requesting it to release its resources.
  Future<void> stop() async {
    final communication = Communication(
      codecs: create_application_message_codecs(
        modules: [const ManagedHostMessaging(null)],
      ),
      options: const MessageSessionOptions(request_timeout: _request_timeout),
    );
    final session = await communication.connect();
    try {
      final info = await session.request(const ManagedHostRequest());
      final target = info.pid;
      if (target == null) {
        throw StateError(
          'Rudra is running in the foreground. Stop it in its own terminal.',
        );
      }

      final exit = DarwinProcessExit.watch(target);
      try {
        try {
          await session.request(ManagedHostRequest(stop_pid: target));
        } on MessageSessionException catch (error) {
          // Graceful shutdown closes sessions, potentially before the
          // response is sent. The native exit event is required either way.
          if (error.code != MessageSessionErrorCode.session_closed) rethrow;
        }
        await exit.wait(_shutdown_timeout);
      } finally {
        exit.close();
      }
    } finally {
      await session.close();
      await communication.done;
    }
  }
}
