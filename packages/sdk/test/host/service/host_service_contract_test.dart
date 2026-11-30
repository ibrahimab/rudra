import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

void main() {
  group('HostServiceStatus', () {
    test('represents an absent service', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.absent,
        is_enabled: null,
        is_registered: false,
        is_running: false,
        start_on_login: null,
      );

      expect(status.is_installed, isFalse);
      expect(status.installation, HostServiceInstallation.absent);
      expect(status.is_enabled, isNull);
      expect(status.is_registered, isFalse);
      expect(status.is_running, isFalse);
      expect(status.start_on_login, isNull);
    });

    test('represents installed but inactive configuration', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.installed,
        is_enabled: true,
        is_registered: false,
        is_running: false,
        start_on_login: false,
      );

      expect(status.is_installed, isTrue);
      expect(status.is_enabled, isTrue);
      expect(status.is_registered, isFalse);
      expect(status.is_running, isFalse);
      expect(status.start_on_login, isFalse);
    });

    test('represents a registered service without a running process', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.installed,
        is_enabled: true,
        is_registered: true,
        is_running: false,
        start_on_login: false,
      );

      expect(status.is_installed, isTrue);
      expect(status.is_registered, isTrue);
      expect(status.is_running, isFalse);
    });

    test('preserves execution independently of activation policy', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.installed,
        is_enabled: false,
        is_registered: true,
        is_running: true,
        start_on_login: true,
      );

      expect(status.is_enabled, isFalse);
      expect(status.is_running, isTrue);
      expect(status.start_on_login, isTrue);
    });

    test('distinguishes incompatible configuration from absence', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.incompatible,
        is_enabled: null,
        is_registered: null,
        is_running: null,
        start_on_login: null,
      );

      expect(status.is_installed, isFalse);
      expect(status.installation, HostServiceInstallation.incompatible);
    });

    test('preserves unknown configuration and native observations', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.unknown,
        is_enabled: null,
        is_registered: null,
        is_running: null,
        start_on_login: null,
      );

      expect(status.is_installed, isFalse);
      expect(status.installation, HostServiceInstallation.unknown);
      expect(status.is_enabled, isNull);
      expect(status.is_registered, isNull);
      expect(status.is_running, isNull);
      expect(status.start_on_login, isNull);
    });

    test('known configuration does not imply known execution state', () {
      const status = HostServiceStatus(
        installation: HostServiceInstallation.installed,
        is_enabled: true,
        is_registered: null,
        is_running: null,
        start_on_login: false,
      );

      expect(status.is_installed, isTrue);
      expect(status.is_registered, isNull);
      expect(status.is_running, isNull);
    });
  });

  group('HostServiceManager capability', () {
    test('service management remains optional', () {
      final registry = HostPlatformRegistry([]);

      expect(registry.find<HostServiceManager>(), isNull);
    });

    test('resolves the manager through its portable contract', () {
      final manager = TestServiceManager();

      final registry = HostPlatformRegistry([TestServicePlugin(manager)]);

      expect(registry.require<HostServiceManager>(), same(manager));

      expect(registry.find<TestServiceManager>(), isNull);
    });

    test('registration and lookup do not inspect the service', () async {
      final manager = TestServiceManager();

      final registry = HostPlatformRegistry([TestServicePlugin(manager)]);

      expect(manager.inspection_count, 0);

      final capability = registry.require<HostServiceManager>();

      expect(manager.inspection_count, 0);

      final status = await capability.inspect();

      expect(manager.inspection_count, 1);
      expect(status, same(manager.status));
    });
  });
}

/// Synthetic platform plugin contributing a portable service manager.
///
/// Registration retains the manager without executing service operations.
final class TestServicePlugin implements HostPlatformPlugin {
  /// Creates a plugin contributing [manager].
  const TestServicePlugin(this.manager);

  /// Inactive service capability contributed during registration.
  final HostServiceManager manager;

  /// Stable service capability identifier.
  @override
  String get id => 'service';

  /// Registers the service manager without inspecting or activating it.
  @override
  void register(HostPlatformRegistration registration) {
    registration.add<HostServiceManager>(manager);
  }
}

/// Synthetic service manager used to verify capability composition.
///
/// Inspection returns controlled evidence.
/// Mutation operations fail because these tests must not activate
/// or modify registered capabilities.
final class TestServiceManager implements HostServiceManager {
  /// Creates an inactive manager with controlled observation state.
  TestServiceManager();

  /// Controlled native service observation.
  final status = const HostServiceStatus(
    installation: HostServiceInstallation.installed,
    is_enabled: true,
    is_registered: false,
    is_running: false,
    start_on_login: false,
  );

  /// Number of explicitly requested service inspections.
  int inspection_count = 0;

  /// Records inspection and returns the controlled observation.
  @override
  Future<HostServiceStatus> inspect() async {
    inspection_count++;

    return status;
  }

  /// Rejects unexpected installation during capability composition.
  @override
  Future<void> install() async {
    fail('Capability composition must not install services.');
  }

  /// Rejects unexpected removal during capability composition.
  @override
  Future<void> uninstall() async {
    fail('Capability composition must not uninstall services.');
  }

  /// Rejects unexpected activation during capability composition.
  @override
  Future<void> start() async {
    fail('Capability composition must not start services.');
  }

  /// Rejects unexpected shutdown during capability composition.
  @override
  Future<void> stop() async {
    fail('Capability composition must not stop services.');
  }

  /// Rejects unexpected activation policy changes.
  @override
  Future<void> enable() async {
    fail('Capability composition must not enable services.');
  }

  /// Rejects unexpected activation policy changes.
  @override
  Future<void> disable() async {
    fail('Capability composition must not disable services.');
  }

  /// Rejects unexpected automatic startup configuration changes.
  @override
  Future<void> set_start_on_login(bool enabled) async {
    fail('Capability composition must not configure login startup.');
  }
}
