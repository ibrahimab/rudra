import 'package:rudra_host/rudra_host.dart';
import 'package:rudra_host/src/plugins/service/macos/macos_host_service_manager.dart';
import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies inactive native service platform capability registration.
///
/// No test resolves an actual account or activates a native resource.
void main() {
  const user = (name: 'fixture', uid: 501, primary_gid: 20);

  group('MacOsHostServicePlugin', () {
    test('contributes native service management through its SDK contract', () {
      final registry = HostPlatformRegistry([
        MacOsHostServicePlugin(user: user),
      ]);

      expect(
        registry.require<HostServiceManager>(),
        isA<MacOsHostServiceManager>(),
      );
    });

    test('retains its registered service capability instance', () {
      final registry = HostPlatformRegistry([
        MacOsHostServicePlugin(user: user),
      ]);

      expect(
        registry.require<HostServiceManager>(),
        same(registry.require<HostServiceManager>()),
      );
    });

    test('declares a stable native service plugin identifier', () {
      final plugin = MacOsHostServicePlugin(user: user);

      expect(plugin.id, 'service.macos.launchagent');
    });

    test('rejects duplicate native service plugin registration', () {
      expect(
        () => HostPlatformRegistry([
          MacOsHostServicePlugin(user: user),
          MacOsHostServicePlugin(user: user),
        ]),
        throwsStateError,
      );
    });

    test('rejects root as a managed native service identity', () {
      expect(
        () => MacOsHostServicePlugin(
          user: const (name: 'root', uid: 0, primary_gid: 0),
        ),
        throwsArgumentError,
      );
    });
  });
}
