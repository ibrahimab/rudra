import 'dart:io';

import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:rudra_sdk/rudra_sdk.dart';

import '../../plugins/service/macos/login/macos_login_integration.dart';
import '../../plugins/service/macos/ownership/macos_service_operation_ownership.dart';
import '../../storage/macos/macos_authorized_group.dart';
import '../../storage/macos/macos_storage_validation.dart';
import '../steps/executable/macos/macos_executable_bundle_provisioner.dart';
import '../steps/runtime/macos/macos_user_runtime_install_step.dart';
import '../steps/storage/macos/macos_shared_storage_provisioner.dart';
import 'macos_installation_context.dart';
import 'macos_removal_receipt.dart';

/// Composes native removal responsibilities in the installation registry.
///
/// For per-user removal, the installer selects step contributions for one
/// trusted installation context and executes applicable steps in reverse
/// dependency order under installation coordination.
///
/// `removal` is the MacOsHostRemoval for the requested scope supplied by
/// native installer composition. Inspect its ordered steps before applying a
/// removal.
///
/// Example:
/// ```dart
/// final registry = HostInstallRegistry(removal.contributions);
/// final step_ids = registry.uninstallation_order.map((step) => step.id).toList();
/// // returns: List<String>
/// ```
final class MacOsHostRemoval {
  /// Retains inactive collaborators for a native removal registry.
  ///
  /// [scope] selects per-user, machine-wide, or data-purge responsibilities.
  /// [context] identifies the selected user for per-user removal.
  /// [services] resolves native account and group evidence.
  /// [validation] checks the trusted storage and runtime boundaries.
  /// [storage] handles shared storage retirement.
  /// [bundle] verifies and retires the managed app.
  /// [receipt] retains confirmation evidence across interrupted removal
  /// attempts.
  /// [login] optionally queries or unregisters the bundled agent in user
  /// context.
  /// [legacy_agent] detects a legacy definition requiring separate retirement.
  /// [service_ownership] resolves per-user coordination when it is available.
  ///
  /// The composition caller holds the installation ownership appropriate to the
  /// operation when applying the contributed steps.
  const MacOsHostRemoval({
    required this.scope,
    required this.context,
    required this.services,
    required this.validation,
    required this.storage,
    required this.bundle,
    required this.receipt,
    required this.login,
    required this.legacy_agent,
    required this.service_ownership,
  });

  /// Requested scope used by contributed steps to decide which evidence and
  /// resources apply.
  final HostRemovalScope scope;

  /// Trusted installation context for the selected user. Machine-wide
  /// composition can omit it.
  final MacOsInstallationContext? context;

  /// Borrowed Directory Services adapter for authorized-group and account
  /// lookup.
  final DarwinDirectoryServices services;

  /// Borrowed validator for machine-wide and per-user native resources.
  final MacOsStorageValidation validation;

  /// Borrowed provisioner responsible for inspecting and removing shared
  /// storage resources.
  final MacOsSharedStorageProvisioner storage;

  /// Borrowed provisioner for the managed executable bundle.
  final MacOsExecutableBundleProvisioner bundle;

  /// Administrator-owned evidence used to verify or resume removal after the
  /// app has been retired.
  final MacOsRemovalReceipt receipt;

  /// Optional native login operation executed in the explicitly selected user’s
  /// login context.
  final Future<MacOsLoginStatus> Function(
    MacOsLoginOperation,
    DarwinUserIdentity,
  )?
  login;

  /// Returns a conflicting legacy agent path for a user, or null when no
  /// conflict was found.
  final Future<String?> Function(DarwinUserIdentity) legacy_agent;

  /// Resolves the per-user service lease respecting the corresponding native
  /// runtime boundary.
  final MacOsServiceOperationOwnership? Function(DarwinUserIdentity)
  service_ownership;

  bool get _machine => scope != HostRemovalScope.user;
  bool get _purge => scope == HostRemovalScope.purge;

  /// Registers in dependency order. The installer reverses it for removal.
  Iterable<HostInstallStep> get contributions => <HostInstallStep>[
    _RemovalContribution(
      'login.confirmation',
      _inspect_receipt,
      receipt.remove,
    ),
    _RemovalContribution(
      'storage.authorized_group',
      _inspect_group,
      _remove_group,
    ),
    _storage_step(
      'storage.shared_directory',
      MacOsSharedStorageResource.data_directory,
    ),
    _storage_step(
      'storage.shared_database',
      MacOsSharedStorageResource.database,
    ),
    _storage_step(
      'storage.runtime_parent',
      MacOsSharedStorageResource.runtime_parent,
    ),
    _RemovalContribution('executable.bundle', _inspect_bundle, _remove_bundle),
    _RemovalContribution(
      'runtime.user_directory',
      _inspect_runtimes,
      _remove_runtimes,
    ),
    _RemovalContribution(
      'service.user_coordination',
      _inspect_service,
      _remove_service,
    ),
    _RemovalContribution('login.registration', _inspect_login, _retire_login),
  ];

  Future<DarwinGroupIdentity?> _group() =>
      MacOsAuthorizedGroup.resolve(services);

  Future<List<DarwinUserIdentity>> _users({
    bool include_service_evidence = true,
  }) async {
    if (context case final target?) {
      await target.validate(services);
      return [target.user];
    }
    await validation.validate_ancestor_boundary();
    final group = await _group();
    final users = <int, DarwinUserIdentity>{};
    void add(DarwinUserIdentity user) {
      final old = users[user.uid];
      if (old != null && old != user) {
        throw StateError(
          'Conflicting Rudra account evidence for UID ${user.uid}.',
        );
      }
      users[user.uid] = user;
    }

    if (group != null) {
      for (final user in await services.group_members(group)) {
        add(user);
      }
    }
    for (final user
        in (await receipt.read())?.users ?? const <DarwinUserIdentity>{}) {
      final current = await services.resolve_user(user.name);
      if (current != user) {
        throw StateError(
          'Previously confirmed Rudra account has changed: ${user.name}.',
        );
      }
      add(user);
    }
    // Earlier lifecycle commands could create a service lock before
    // provisioning any group membership or runtime directory.
    if (include_service_evidence) {
      for (final MapEntry(key: name, value: home)
          in (await services.local_home_paths()).entries) {
        if (home == '/' || home == '/var/empty' || home == '/dev/null')
          continue;
        try {
          if (_home_has_service_evidence(home)) {
            add(await services.resolve_user(name));
          }
        } on FileSystemException catch (error) {
          if (error.osError?.errorCode == 13 &&
              macos_effective_uid() != validation.administrator_uid) {
            throw FileSystemException(
              'Run the machine-wide removal plan with administrator authorization '
              'to inspect the service files for $name.',
              error.path,
              error.osError,
            );
          }
          rethrow;
        }
      }
    }
    if (await validation.has_runtime_parent(group?.gid)) {
      for (final entry in Directory(
        validation.runtime_directory,
      ).listSync(followLinks: false)) {
        final name = entry.uri.pathSegments
            .where((segment) => segment.isNotEmpty)
            .last;
        final uid = int.tryParse(name);
        if (uid == null || uid <= 0 || '$uid' != name) {
          throw FileSystemException(
            'Unexpected runtime parent entry.',
            entry.path,
          );
        }
        add(await services.resolve_uid(uid));
      }
    }
    return users.values.toList()
      ..sort((first, second) => first.uid.compareTo(second.uid));
  }

  bool _home_has_service_evidence(String home) {
    // Service ownership and legacy provisioning reject symbolic home
    // ancestors. Check them before reaching into an unrelated system home.
    var directory = '';
    for (final component in home.split('/').skip(1)) {
      if (component.isEmpty) return false;
      directory = '$directory/$component';
      final entry = MacOsStorageValidation.inspect_entry(directory);
      if (entry == null || entry.metadata.type != DarwinFileType.directory) {
        return false;
      }
    }
    final paths = [
      '$home/Library/${MacOsServiceOperationOwnership.lock_name}',
      '$home/Library/LaunchAgents/${MacOsResourceLayout.legacy_agent_label}.plist',
    ];
    for (final path in paths) {
      try {
        DarwinLStat().inspect(path);
        return true;
      } on FileSystemException catch (error) {
        final code = error.osError?.errorCode;
        if (code != 2 && code != 20) rethrow;
      }
    }
    return false;
  }

  Future<bool> _retain_history() async =>
      !_purge &&
      (!_machine ||
          (await storage.removal_paths(MacOsSharedStorageResource.database))
              .isNotEmpty);

  _RemovalContribution _storage_step(
    String id,
    MacOsSharedStorageResource resource,
  ) {
    final known = switch (resource) {
      MacOsSharedStorageResource.data_directory => [validation.data_directory],
      MacOsSharedStorageResource.runtime_parent => [
        validation.runtime_directory,
      ],
      MacOsSharedStorageResource.database => [
        validation.database_path,
        '${validation.database_path}-wal',
        '${validation.database_path}-shm',
      ],
    };
    return _RemovalContribution(id, () async {
      if (!_machine) {
        return _satisfied(
          'Preserve ${known.join(', ')} for other installations and retained history.',
        );
      }
      final remove =
          resource == MacOsSharedStorageResource.runtime_parent ||
          !await _retain_history();
      final present = await storage.removal_paths(resource);
      if (present.isEmpty) return _satisfied('Absent: ${known.join(', ')}.');
      if (remove) return _change('Remove ${present.join(', ')}.');
      final reason = resource == MacOsSharedStorageResource.runtime_parent
          ? 'it serves the other user installations'
          : 'it preserves historical workflow data';
      return _satisfied('Retain ${present.join(', ')} because $reason.');
    }, () => storage.remove(resource));
  }

  Future<HostInstallInspection> _inspect_group() async {
    final group = await _group();
    if (group == null)
      return _satisfied('The dedicated Rudra group is absent.');
    final retain = await _retain_history();
    if (retain) {
      final reason = _machine
          ? 'they authorize access to retained workflow history'
          : 'they authorize other installations and access to workflow history';
      return _satisfied(
        'Retain the Rudra group and memberships because $reason.',
      );
    }
    await services.group_members(group);
    return _change(
      'Remove dedicated group ${group.name} (GID ${group.gid}) and its memberships.',
    );
  }

  Future<void> _remove_group() async {
    final group = await _group();
    if (group != null) await services.delete_group(group);
  }

  Future<HostInstallInspection> _inspect_receipt() async {
    if (await receipt.read() == null)
      return _satisfied('Absent: ${receipt.path}.');
    final retain = await _retain_history();
    return retain
        ? _satisfied(
            'Retain ${receipt.path} to verify native login removal during a later purge.',
          )
        : _change('Remove native login confirmation at ${receipt.path}.');
  }

  Future<HostInstallInspection> _inspect_bundle() async {
    if (!_machine) {
      await validation.validate_ancestor_boundary();
      final path = bundle.bundle_directory;
      final installed = MacOsStorageValidation.inspect_entry(path) != null;
      return _satisfied(
        installed
            ? 'Retain $path for other user installations.'
            : 'Absent: $path.',
      );
    }
    final manifest = await bundle.removal_manifest();
    final retired = bundle.inspect_retired_bundle(
      (await receipt.read())?.manifest ?? {},
    );
    if (manifest.isNotEmpty && retired.isNotEmpty) {
      throw FileSystemException(
        'An installed and a retired Rudra bundle both exist.',
        bundle.bundle_directory,
      );
    }
    if (manifest.isEmpty && retired.isEmpty) {
      return _satisfied(
        'Absent: ${bundle.bundle_directory} and ${bundle.retired_bundle_directory}, including the executable, native libraries and bundled login definition.',
      );
    }
    return _change(
      'Remove ${bundle.bundle_directory} and its bundled components.',
    );
  }

  Future<void> _remove_bundle() async =>
      bundle.remove((await receipt.read())?.manifest ?? {});

  MacOsUserRuntimeInstallStep _runtime(DarwinUserIdentity user) =>
      MacOsUserRuntimeInstallStep(
        context: MacOsInstallationContext(user: user),
        directory_services: services,
        validation: validation,
      );

  Future<HostInstallInspection> _inspect_runtimes() async {
    final pending = <String>[];
    for (final user in await _users()) {
      final step = _runtime(user);
      final result = await step.inspect(HostInstallOperation.uninstall);
      if (result.disposition == HostInstallDisposition.blocked) return result;
      if (result.disposition == HostInstallDisposition.change_required) {
        pending.add(step.runtime_directory);
      }
    }
    return pending.isEmpty
        ? _satisfied(
            _machine
                ? 'Known private Rudra runtimes are absent under ${validation.runtime_directory}.'
                : 'Absent: ${_runtime(context!.user).runtime_directory}, including its ownership lock and socket.',
          )
        : _change(
            'Remove private runtimes, inactive locks and abandoned sockets at ${pending.join(', ')}.',
          );
  }

  Future<void> _remove_runtimes() async {
    for (final user in await _users()) {
      await _runtime(user).uninstall();
    }
  }

  Future<HostInstallInspection> _inspect_service() async {
    final paths = <String>[];
    for (final user in await _users()) {
      final operation = service_ownership(user);
      final lock = await operation?.inspect_removal(probe: true);
      if (lock != null) paths.add(lock.path);
    }
    return paths.isEmpty
        ? _satisfied(
            'Known per-user Rudra service coordination files are absent.',
          )
        : _change(
            'Retire ${paths.join(', ')} under exclusive machine ownership.',
          );
  }

  Future<void> _remove_service() async {
    for (final user in await _users()) {
      await service_ownership(user)?.retire();
    }
  }

  Future<HostInstallInspection> _inspect_login() async {
    final users = await _users();
    for (final user in users) {
      final legacy = await legacy_agent(user);
      if (legacy != null) {
        throw FileSystemException(
          'Legacy Rudra login definition for ${user.name} requires verified manual retirement.',
          legacy,
        );
      }
    }

    if (login == null)
      return _satisfied(
        'Native login confirmation is supplied by the fixture.',
      );
    final manifest = await bundle.removal_manifest();
    final proof = await receipt.read();
    if (manifest.isEmpty) {
      final enrolled = _machine
          ? await _users(include_service_evidence: false)
          : users;
      for (final user in enrolled) {
        if (proof?.users.contains(user) ?? false) continue;
        final group = await _group();
        final had_access =
            group != null &&
            (await services.group_ids(user.name)).contains(group.gid);
        final runtime = await _runtime(user)
            .inspect(HostInstallOperation.uninstall);
        if (_machine ||
            had_access ||
            runtime.disposition != HostInstallDisposition.satisfied) {
          throw FileSystemException(
            'Cannot confirm native login removal for ${user.name}. Restore the trusted Rudra.app at its installed path and retry.',
            bundle.bundle_directory,
          );
        }
      }
      if (_machine &&
          proof == null &&
          enrolled.isEmpty &&
          (await storage.removal_paths(
            MacOsSharedStorageResource.data_directory,
          )).isNotEmpty) {
        throw FileSystemException(
          'Rudra storage exists without an app or confirmed login inventory. '
          'Restore the trusted installed bundle and account evidence.',
          bundle.bundle_directory,
        );
      }
      return _satisfied(
        'Native login registration is absent for known Rudra installations.',
      );
    }

    if (_machine && await _group() == null) {
      throw StateError(
        'Cannot establish Rudra login inventory without the dedicated group. Restore its trusted authorization record.',
      );
    }

    final registered = <String>[];
    for (final user in users) {
      if (_is_registered(
        await _native_login(MacOsLoginOperation.status, user),
      )) {
        registered.add(user.name);
      }
    }
    if (registered.isNotEmpty)
      return _change('Unregister native login for ${registered.join(', ')}.');
    if (_machine &&
        (proof == null ||
            !users.every(proof.users.contains) ||
            proof.manifest.length != manifest.length ||
            manifest.entries.any(
              (entry) => proof.manifest[entry.key] != entry.value,
            ))) {
      return _change('Record native login confirmation for bundle removal.');
    }
    return _satisfied(
      'Native login registration is absent for ${users.map((user) => user.name).join(', ')}.',
    );
  }

  Future<void> _retire_login() async {
    final manifest = await bundle.removal_manifest();
    final users = await _users();
    for (final user in users) {
      final legacy = await legacy_agent(user);
      if (legacy != null) {
        throw FileSystemException(
          'Legacy Rudra login definition appeared during removal.',
          legacy,
        );
      }
      if (_is_registered(
        await _native_login(MacOsLoginOperation.unregister, user),
      )) {
        throw StateError(
          'macOS still reports a Rudra registration for ${user.name}.',
        );
      }
    }
    if (_machine) await receipt.write(users, manifest);
  }

  Future<MacOsLoginStatus> _native_login(
    MacOsLoginOperation operation,
    DarwinUserIdentity user,
  ) async {
    try {
      await MacOsInstallationContext(user: user).validate(services);
      return await login!(operation, user);
    } catch (error) {
      throw StateError(
        'Native Rudra login ${operation.name} failed for ${user.name} (UID ${user.uid}): $error',
      );
    }
  }

  bool _is_registered(MacOsLoginStatus status) =>
      status == MacOsLoginStatus.enabled ||
      status == MacOsLoginStatus.requires_approval;
}

HostInstallInspection _satisfied(String description) => HostInstallInspection(
  disposition: HostInstallDisposition.satisfied,
  description: description,
);

HostInstallInspection _change(String description) => HostInstallInspection(
  disposition: HostInstallDisposition.change_required,
  description: description,
);

/// Adapts a native responsibility to the portable removal registry.
final class _RemovalContribution implements HostInstallStep {
  const _RemovalContribution(this.id, this._inspect, this._remove);

  @override
  final String id;

  final Future<HostInstallInspection> Function() _inspect;
  final Future<void> Function() _remove;

  @override
  Set<String> get prerequisites => const {};

  @override
  Future<HostInstallInspection> inspect(HostInstallOperation operation) async {
    try {
      return await _inspect();
    } catch (error) {
      return HostInstallInspection(
        disposition: HostInstallDisposition.blocked,
        description: error.toString(),
      );
    }
  }

  @override
  Future<void> install() =>
      throw UnsupportedError('Removal contributions cannot install.');

  @override
  Future<void> uninstall() => _remove();
}
