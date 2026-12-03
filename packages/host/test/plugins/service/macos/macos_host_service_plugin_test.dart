import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_host_service_manager.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies inactive native service platform capability registration.
///
/// No test resolves an actual account or activates a native resource.
void main() {
  const user = (name: 'fixture', uid: 501, primary_gid: 20);

  MacOsHostServicePlugin plugin([DarwinUserIdentity identity = user]) =>
      MacOsHostServicePlugin(
        user: identity,
        inspect_installation: () => throw StateError('Unexpected inspection'),
        provision: () => throw StateError('Unexpected provisioning'),
      );

  group('MacOsHostServicePlugin', () {
    test('contributes native service management through its SDK contract', () {
      final registry = HostPlatformRegistry([plugin()]);

      expect(
        registry.require<HostServiceManager>(),
        isA<MacOsHostServiceManager>(),
      );
    });

    test('retains its registered service capability instance', () {
      final registry = HostPlatformRegistry([plugin()]);

      expect(
        registry.require<HostServiceManager>(),
        same(registry.require<HostServiceManager>()),
      );
    });

    test('declares a stable native service plugin identifier', () {
      expect(plugin().id, 'service.macos.launchagent');
    });

    test('rejects duplicate native service plugin registration', () {
      expect(
        () => HostPlatformRegistry([plugin(), plugin()]),
        throwsStateError,
      );
    });

    test('rejects root as a managed native service identity', () {
      expect(
        () => plugin((name: 'root', uid: 0, primary_gid: 0)),
        throwsArgumentError,
      );
    });
  });
}
