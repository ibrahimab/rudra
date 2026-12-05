import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';

/// Retains an acquired machine-wide installation coordination lock.
///
/// The lease owns its native descriptor until explicitly released
/// or until the owning process terminates.
///
/// Run with administrator authorization against the intended installation,
/// using a registry of native installation steps.
///
/// ```dart
/// import 'package:rudra_host/src/ownership/macos/macos_installation_ownership.dart';
/// import 'package:rudra_sdk/rudra_sdk.dart';
///
/// Future<void> main() async {
///   Future<void> install_with_lease(
///     MacOsInstallationOwnership ownership,
///     HostInstaller installer,
///   ) async {
///     final lease = await ownership.acquire_installer(); // returns: MacOsInstallationLease
///     try {
///       await installer.install(); // returns: HostInstallResult
///     } finally {
///       await lease.release();
///     }
///   }
/// }
/// ```
final class MacOsInstallationLease implements HostOwnershipLease {
  /// Takes ownership of an acquired native descriptor.
  ///
  /// [native] supplies descriptor disposal.
  /// [descriptor] identifies the acquired native resource.
  /// [path] identifies its associated filesystem entry.
  /// [mode] describes the retained coordination lock.
  MacOsInstallationLease({
    required DarwinFlock native,
    required int descriptor,
    required String path,
    required this.mode,
  }) : _native = native,
       _descriptor = descriptor,
       _path = path;

  /// Native locking capability responsible for descriptor disposal.
  final DarwinFlock _native;

  /// Acquired descriptor retaining the machine-wide coordination lock.
  final int _descriptor;

  /// Associated lock file location retained for native diagnostics.
  final String _path;

  /// Whether disposal of the acquired descriptor has been attempted.
  ///
  /// Prevents repeated disposal from accidentally closing an
  /// unrelated descriptor after native descriptor-number reuse.
  bool _release_attempted = false;

  /// Concurrency permitted while this lease remains acquired.
  final DarwinLockMode mode;

  /// Describes the descriptor while this lease is still held.
  int get descriptor {
    if (_release_attempted)
      throw StateError('Installation lease was released.');
    return _descriptor;
  }

  /// Releases the native coordination resource.
  ///
  /// Repeated calls do not attempt descriptor disposal again.
  /// Native disposal failures propagate.
  ///
  /// Release does not unlink the associated lock file.
  @override
  Future<void> release() async {
    if (_release_attempted) {
      return;
    }

    // A closed native descriptor number may subsequently be reused.
    // Never attempt to close it more than once.
    _release_attempted = true;

    _native.release(descriptor: _descriptor, path: _path);
  }
}
