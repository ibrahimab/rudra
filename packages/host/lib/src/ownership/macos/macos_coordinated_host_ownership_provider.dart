import 'package:rudra_sdk/rudra_sdk.dart';

import '../ownership_rollback.dart';
import 'macos_host_ownership_provider.dart';
import 'macos_installation_ownership.dart';

/// Establishes machine-wide coordination and exclusive per-user ownership.
///
/// Independent users may run hosts concurrently. Installation excludes
/// all participating hosts while retaining exclusive machine-wide ownership.
///
/// Acquisition establishes the machine-wide shared lease before acquiring
/// exclusive per-user ownership.
///
/// Supply the host operation that owns all resources until it returns. Run
/// against provisioned macOS runtime resources.
///
/// ```dart
/// import 'package:rudra_host/src/ownership/macos/macos_coordinated_host_ownership_provider.dart';
///
/// Future<void> main() async {
///   Future<void> with_ownership(Future<void> Function() execute_host) async {
///     const provider = MacOsCoordinatedHostOwnershipProvider();
///     // returns: MacOsCoordinatedHostOwnershipProvider
///     final lease = await provider.acquire(); // returns: HostOwnershipLease
///
///     try {
///       await execute_host();
///     } finally {
///       await lease.release();
///     }
///   }
/// }
/// ```
final class MacOsCoordinatedHostOwnershipProvider
    implements HostOwnershipProvider {
  /// Creates an inactive coordinated host ownership provider.
  ///
  /// [installation_ownership] supplies machine-wide coordination.
  /// [user_ownership] supplies exclusive per-user ownership.
  ///
  /// Production uses the native defaults. Alternative providers support
  /// trusted isolated composition and integration testing.
  const MacOsCoordinatedHostOwnershipProvider({
    MacOsInstallationOwnership installation_ownership =
        const MacOsInstallationOwnership(),
    HostOwnershipProvider user_ownership = const MacOsHostOwnershipProvider(),
  }) : _installation_ownership = installation_ownership,
       _user_ownership = user_ownership;

  /// Machine-wide host and installation coordination.
  final MacOsInstallationOwnership _installation_ownership;

  /// Independent exclusive per-user host ownership.
  final HostOwnershipProvider _user_ownership;

  /// Acquires the combined host ownership resource.
  ///
  /// Returns a lease retaining both machine-wide shared ownership
  /// and exclusive per-user ownership.
  ///
  /// If per-user acquisition fails, attempts to release the machine-wide
  /// lease before propagating the failure. If release also fails,
  /// [OwnershipDisposalException] retains both errors and their stacks.
  ///
  /// Native contention and acquisition failures propagate.
  @override
  Future<HostOwnershipLease> acquire() async {
    final machine = await _installation_ownership.acquire_host();

    return run_with_ownership_rollback(machine, () async {
      final user = await _user_ownership.acquire();

      return _MacOsCoordinatedHostOwnershipLease(machine: machine, user: user);
    });
  }
}

/// Retains both native ownership scopes for one host lifecycle.
///
/// Machine-wide coordination is released only after per-user ownership
/// disposal has completed successfully.
final class _MacOsCoordinatedHostOwnershipLease implements HostOwnershipLease {
  /// Takes ownership of the acquired [machine] and [user] leases.
  _MacOsCoordinatedHostOwnershipLease({
    required HostOwnershipLease machine,
    required HostOwnershipLease user,
  }) : _machine = machine,
       _user = user;

  /// Machine-wide shared ownership.
  final HostOwnershipLease _machine;

  /// Exclusive per-user host ownership.
  final HostOwnershipLease _user;

  /// Retained release result, including unsuccessful disposal.
  Future<void>? _releasing;

  /// Releases the combined ownership resource.
  ///
  /// Repeated calls return the original disposal result.
  ///
  /// Machine-wide ownership remains retained when per-user
  /// ownership disposal cannot be confirmed.
  @override
  Future<void> release() => _releasing ??= _release();

  /// Disposes of the acquired ownership scopes in reverse order.
  ///
  /// Native disposal failures propagate. Failure to release per-user
  /// ownership prevents machine-wide lease release.
  Future<void> _release() async {
    // Do not release machine-wide coordination through a finally block.
    // Unconfirmed per-user disposal must prevent installer admission.
    await _user.release();

    await _machine.release();
  }
}
