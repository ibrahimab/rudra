import 'package:rudra_sdk/rudra_sdk.dart';
import 'package:test/test.dart';

/// Verifies typed capability registration stays inert until the capability is
/// used.
void main() {
  group('HostPlatformRegistry', () {
    test('supports an empty plugin configuration', () {
      final registry = HostPlatformRegistry([]);

      expect(registry.find<ServiceCapability>(), isNull);
    });

    test('resolves a capability by its declared contract', () {
      final service = ServiceImplementation();

      final registry = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            registration.add<ServiceCapability>(service);
          },
        ),
      ]);

      expect(registry.require<ServiceCapability>(), same(service));

      expect(registry.find<ServiceImplementation>(), isNull);
    });

    test('independent plugins contribute independent capabilities', () {
      final service = ServiceImplementation();
      const power = PowerImplementation();

      final registry = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            registration.add<ServiceCapability>(service);
          },
        ),
        TestPlugin(
          id: 'power',
          contribute: (registration) {
            registration.add<PowerCapability>(power);
          },
        ),
      ]);

      expect(registry.require<ServiceCapability>(), same(service));

      expect(registry.require<PowerCapability>(), same(power));
    });

    test('one plugin may contribute multiple capabilities', () {
      final service = ServiceImplementation();
      const power = PowerImplementation();

      final registry = HostPlatformRegistry([
        TestPlugin(
          id: 'combined',
          contribute: (registration) {
            registration.add<ServiceCapability>(service);
            registration.add<PowerCapability>(power);
          },
        ),
      ]);

      expect(registry.require<ServiceCapability>(), same(service));

      expect(registry.require<PowerCapability>(), same(power));
    });

    test('registration and lookup do not activate capabilities', () {
      final service = ServiceImplementation();

      final registry = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            registration.add<ServiceCapability>(service);
          },
        ),
      ]);

      expect(service.activation_count, 0);

      final capability = registry.require<ServiceCapability>();

      expect(service.activation_count, 0);

      capability.activate();

      expect(service.activation_count, 1);
    });

    test('rejects blank plugin identifiers', () {
      expect(
        () => HostPlatformRegistry([
          TestPlugin(
            id: ' ',
            contribute: (_) {
              fail('Invalid plugin must not register capabilities.');
            },
          ),
        ]),
        throwsArgumentError,
      );
    });

    test('rejects duplicate plugin identifiers', () {
      expect(
        () => HostPlatformRegistry([
          TestPlugin(id: 'duplicate', contribute: (_) {}),
          TestPlugin(
            id: 'duplicate',
            contribute: (_) {
              fail('Duplicate plugin must not be registered.');
            },
          ),
        ]),
        throwsStateError,
      );
    });

    test('rejects duplicate capabilities from one plugin', () {
      expect(
        () => HostPlatformRegistry([
          TestPlugin(
            id: 'service',
            contribute: (registration) {
              registration.add<ServiceCapability>(ServiceImplementation());

              registration.add<ServiceCapability>(ServiceImplementation());
            },
          ),
        ]),
        throwsStateError,
      );
    });

    test('rejects conflicting providers across plugins', () {
      expect(
        () => HostPlatformRegistry([
          TestPlugin(
            id: 'first',
            contribute: (registration) {
              registration.add<ServiceCapability>(ServiceImplementation());
            },
          ),
          TestPlugin(
            id: 'second',
            contribute: (registration) {
              registration.add<ServiceCapability>(ServiceImplementation());
            },
          ),
        ]),
        throwsStateError,
      );
    });

    test('missing optional capabilities return null', () {
      final registry = HostPlatformRegistry([]);

      expect(registry.find<PowerCapability>(), isNull);
    });

    test('missing required capabilities fail explicitly', () {
      final registry = HostPlatformRegistry([]);

      expect(registry.require<PowerCapability>, throwsStateError);
    });

    test('registration scopes close after plugin registration', () {
      late HostPlatformRegistration retained_registration;

      final registry = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            retained_registration = registration;

            registration.add<ServiceCapability>(ServiceImplementation());
          },
        ),
      ]);

      expect(
        () => retained_registration.add<PowerCapability>(
          const PowerImplementation(),
        ),
        throwsStateError,
      );

      expect(registry.find<PowerCapability>(), isNull);
    });

    test('plugin failures propagate and close registration scopes', () {
      late HostPlatformRegistration retained_registration;

      final failure = StateError('Registration failed.');

      expect(
        () => HostPlatformRegistry([
          TestPlugin(
            id: 'failing',
            contribute: (registration) {
              retained_registration = registration;

              registration.add<ServiceCapability>(ServiceImplementation());

              throw failure;
            },
          ),
        ]),
        throwsA(same(failure)),
      );

      expect(
        () => retained_registration.add<PowerCapability>(
          const PowerImplementation(),
        ),
        throwsStateError,
      );
    });

    test('independent registries retain independent providers', () {
      final first_service = ServiceImplementation();
      final second_service = ServiceImplementation();

      final first = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            registration.add<ServiceCapability>(first_service);
          },
        ),
      ]);

      final second = HostPlatformRegistry([
        TestPlugin(
          id: 'service',
          contribute: (registration) {
            registration.add<ServiceCapability>(second_service);
          },
        ),
      ]);

      expect(first.require<ServiceCapability>(), same(first_service));

      expect(second.require<ServiceCapability>(), same(second_service));
    });
  });
}

/// Synthetic service capability used to verify explicit activation.
///
/// Use the test registry's service contract to exercise activation through
/// its interface.
///
/// Example:
/// ```dart
/// final ServiceCapability service = ServiceImplementation();
/// service.activate();
/// ```
abstract interface class ServiceCapability {
  /// Activates the fixture capability so tests can detect eager activation.
  void activate();
}

/// Inactive service implementation recording activation requests.
///
/// The test can inspect how many times the capability was activated.
///
/// Example:
/// ```dart
/// final service = ServiceImplementation();
/// service.activate();
/// assert(service.activation_count == 1);
/// ```
final class ServiceImplementation implements ServiceCapability {
  /// Number of explicit activations recorded by this fixture.
  int activation_count = 0;

  /// Increments the observable activation count.
  @override
  void activate() {
    activation_count++;
  }
}

/// Independent synthetic capability used to verify typed registration.
///
/// Register the test implementation under its declared interface.
///
/// Example:
/// ```dart
/// final registry = HostPlatformRegistry([
///   TestPlugin(
///     id: 'power',
///     contribute: (registration) {
///       registration.add<PowerCapability>(const PowerImplementation());
///     },
///   ),
/// ]);
/// final capability = registry.require<PowerCapability>();
/// ```
abstract interface class PowerCapability {}

/// Inactive implementation of the synthetic power capability.
///
/// A registry returns the instance registered under the power capability
/// contract.
///
/// Example:
/// ```dart
/// const power = PowerImplementation();
/// final registry = HostPlatformRegistry([
///   TestPlugin(
///     id: 'power',
///     contribute: (registration) => registration.add<PowerCapability>(power),
///   ),
/// ]);
/// assert(identical(registry.require<PowerCapability>(), power));
/// ```
final class PowerImplementation implements PowerCapability {
  /// Creates the inert power capability used for typed lookup.
  const PowerImplementation();
}

/// Synthetic plugin delegating registration to a test-owned callback.
///
/// Supply a registration callback to populate the test capability registry.
///
/// Example:
/// ```dart
/// final plugin = TestPlugin(
///   id: 'service',
///   contribute: (registration) {
///     registration.add<ServiceCapability>(ServiceImplementation());
///   },
/// );
/// final registry = HostPlatformRegistry([plugin]);
/// final service = registry.require<ServiceCapability>();
/// ```
final class TestPlugin implements HostPlatformPlugin {
  /// Creates a plugin with [id] and a test-supplied [contribute] callback.
  const TestPlugin({required this.id, required this.contribute});

  /// Fixture identifier used by registration.
  @override
  final String id;

  /// Callback declaring the capabilities needed for the current test.
  final void Function(HostPlatformRegistration) contribute;

  /// Delegates declarative registration to [contribute] with the supplied
  /// [registration].
  @override
  void register(HostPlatformRegistration registration) {
    contribute(registration);
  }
}
