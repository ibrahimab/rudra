import 'dart:io';

import 'darwin_identity.dart';

/// Identifies a resolved operating-system user.
///
/// `name` is the resolved account name, `uid` is its native
/// user identifier and `primary_gid` identifies its primary group.
///
/// Resolve the username through Directory Services before choosing the user
/// runtime. Use its numeric UID for ownership checks.
typedef DarwinUserIdentity = ({String name, int uid, int primary_gid});

/// Identifies a resolved local macOS group.
///
/// `name` is the group's short name, `gid` is its numeric group
/// identifier and `real_name` is its Directory Services display name.
///
/// Resolve the authorized group to a numeric GID before verifying that the
/// shared storage uses the intended group.
typedef DarwinGroupIdentity = ({String name, int gid, String real_name});

/// Executes a native executable with explicitly supplied arguments.
///
/// Returns the completed process result. Process creation failures
/// propagate to the caller.
///
/// Substitution supports isolated testing without modifying native
/// Directory Services records.
///
/// Tests can inject a runner that returns canned Directory Services command
/// results, leaving production account lookup on the native adapter.
typedef DarwinProcessRunner = Future<ProcessResult> Function(
  String executable,
  List<String> arguments,
);

/// Reports an unsuccessful or unverifiable Directory Services operation.
///
/// A malformed or unsuccessful account lookup reports the attempted operation
/// through this typed error rather than providing guessed identity data.
///
/// Handle this when a native account lookup fails to execute or returns
/// invalid data.
///
/// Example:
/// ```dart
/// final services = DarwinDirectoryServices();
/// try {
///   final user = await services.resolve_user('alice'); // returns: DarwinUserIdentity
/// } on DarwinDirectoryServicesException catch (error) {
///   final diagnostic = error.message;
/// }
/// ```
final class DarwinDirectoryServicesException implements Exception {
  /// Creates an exception describing the encountered [message].
  const DarwinDirectoryServicesException(this.message);

  /// Diagnostic description of the native operation failure.
  final String message;

  /// Formats native Directory Services failure details for diagnostics.
  @override
  String toString() => 'Darwin Directory Services: $message';
}

/// Provides explicit access to macOS Directory Services.
///
/// Resolves operating-system identities, inspects local groups and
/// performs administrator-authorized group mutations.
///
/// Construction performs no native operations.
///
/// Example:
/// ```dart
/// final directory_services = DarwinDirectoryServices();
///
/// final user = await directory_services.resolve_user('alice'); // returns: DarwinUserIdentity
/// final groups = await directory_services.group_ids(user.name); // returns: Set<int>
///
/// print(user.uid); // prints: the resolved account’s numeric UID
/// print(groups); // prints: the account’s current group IDs
/// ```
abstract interface class DarwinDirectoryServices {
  /// Creates an inactive Directory Services capability.
  ///
  /// [run] optionally substitutes native process execution.
  /// [effective_uid] optionally substitutes effective identity resolution.
  ///
  /// Production consumers should use the default implementations.
  factory DarwinDirectoryServices({
    DarwinProcessRunner? run,
    int Function()? effective_uid,
  }) {
    return _DarwinDirectoryServices(
      run: run ?? _run_native,
      effective_uid: effective_uid ?? macos_effective_uid,
    );
  }

  /// Resolves the native identity of [username].
  ///
  /// Returns the canonical account name, UID and primary GID.
  /// Throws [DarwinDirectoryServicesException] when the supplied
  /// account cannot be reliably resolved.
  Future<DarwinUserIdentity> resolve_user(String username);

  /// Lists local account records and their configured home paths.
  Future<Map<String, String>> local_home_paths();

  /// Resolves and revalidates a numeric user identity.
  Future<DarwinUserIdentity> resolve_uid(int uid);

  /// Enumerates the dedicated group's direct users and validates its record.
  Future<List<DarwinUserIdentity>> group_members(DarwinGroupIdentity group);

  /// Removes an unchanged, validated local group and its memberships.
  Future<void> delete_group(DarwinGroupIdentity group);

  /// Resolves the local group identified by [name].
  ///
  /// Returns null when no local or system-resolved group exists.
  ///
  /// Throws [DarwinDirectoryServicesException] when group identity
  /// is ambiguous, conflicting or cannot be reliably established.
  Future<DarwinGroupIdentity?> resolve_group(String name);

  /// Returns the native group identifiers associated with [username].
  ///
  /// This explicitly resolves the supplied user's membership rather
  /// than assuming the identity of the calling process.
  Future<Set<int>> group_ids(String username);

  /// Creates a new local group identified by [name].
  ///
  /// [real_name] supplies its Directory Services display name.
  /// macOS allocates the numeric GID.
  ///
  /// Requires administrator privileges and an absent group.
  /// Existing groups are never deliberately replaced.
  ///
  /// Throws [DarwinDirectoryServicesException] on failure.
  Future<void> create_group({required String name, required String real_name});

  /// Adds [user] to the supplied [group].
  ///
  /// Requires administrator privileges. Both identities are
  /// revalidated before mutation.
  ///
  /// An existing membership requires no modification.
  ///
  /// Throws [DarwinDirectoryServicesException] on failure.
  Future<void> add_member({
    required DarwinGroupIdentity group,
    required DarwinUserIdentity user,
  });
}

/// Executes a macOS system executable without a shell intermediary.
///
/// [executable] identifies the system executable and [arguments]
/// contains its individual argument values.
///
/// Throws [UnsupportedError] outside macOS. Native process failures
/// propagate to the caller.
Future<ProcessResult> _run_native(String executable, List<String> arguments) {
  if (!Platform.isMacOS) {
    throw UnsupportedError('Darwin Directory Services requires macOS.');
  }

  return Process.run(
    executable,
    arguments,
    runInShell: false,
    environment: const {'LC_ALL': 'C'},
  );
}

/// Implements Directory Services operations through macOS system tools.
final class _DarwinDirectoryServices implements DarwinDirectoryServices {
  /// Creates the capability using supplied native operations.
  ///
  /// [run] executes native processes and [effective_uid] resolves
  /// the administrator performing privileged mutations.
  const _DarwinDirectoryServices({
    required DarwinProcessRunner run,
    required int Function() effective_uid,
  }) : _run = run,
       _effective_uid = effective_uid;

  /// Executes native Directory Services commands.
  final DarwinProcessRunner _run;

  /// Resolves the effective identity of the calling process.
  final int Function() _effective_uid;

  /// Effective UID required for privileged group mutations.
  static const _administrator_uid = 0;

  /// Local macOS Directory Services node.
  static const _local_node = '/Local/Default';

  /// Native user and group identity executable.
  static const _id = '/usr/bin/id';

  /// Native Directory Services record inspection executable.
  static const _dscl = '/usr/bin/dscl';

  /// Native group administration executable.
  static const _dseditgroup = '/usr/sbin/dseditgroup';

  /// Native system directory lookup executable.
  static const _dscacheutil = '/usr/bin/dscacheutil';

  /// Supported account and group short-name syntax.
  ///
  /// Restricts input to unambiguous short names rather than numeric
  /// identities, command options or directory record paths.
  static final _short_name_pattern = RegExp(r'^[A-Za-z_][A-Za-z0-9_.-]*$');

  @override
  Future<DarwinUserIdentity> resolve_user(String username) async {
    _validate_short_name(username);

    final name = await _execute(_id, ['-un', username]);

    if (name != username) {
      throw DarwinDirectoryServicesException(
        'Account identity is not canonical: $username.',
      );
    }

    final uid = _parse_identifier(await _execute(_id, ['-u', username]));

    final primary_gid = _parse_identifier(
      await _execute(_id, ['-g', username]),
    );

    return (name: name, uid: uid, primary_gid: primary_gid);
  }

  @override
  Future<DarwinGroupIdentity?> resolve_group(String name) async {
    _validate_short_name(name);

    final local_groups = await _local_groups();

    final matches = local_groups.where(
      (entry) => entry.name.toLowerCase() == name.toLowerCase(),
    );

    final resolved = await _lookup_group('name', name);

    if (matches.isEmpty) {
      // A group outside the local node may already occupy this
      // name in the effective system identity namespace.
      if (resolved != null) {
        throw DarwinDirectoryServicesException(
          'Group $name resolves outside the local directory.',
        );
      }

      return null;
    }

    if (matches.length != 1 || matches.single.name != name) {
      throw DarwinDirectoryServicesException(
        'Ambiguous local group identity: $name.',
      );
    }

    final local = matches.single;

    final gid_matches = local_groups.where((entry) => entry.gid == local.gid);

    if (gid_matches.length != 1) {
      throw DarwinDirectoryServicesException(
        'Conflicting local group identifier: ${local.gid}.',
      );
    }

    if (resolved == null ||
        resolved.name != name ||
        resolved.gid != local.gid) {
      throw DarwinDirectoryServicesException(
        'Inconsistent system group resolution: $name.',
      );
    }

    // Verify that lookup by numeric GID also identifies the
    // same group before allowing filesystem authorization.
    final numeric = await _lookup_group('gid', local.gid.toString());

    if (numeric == null || numeric.name != name || numeric.gid != local.gid) {
      throw DarwinDirectoryServicesException(
        'Inconsistent numeric group resolution: $name.',
      );
    }

    final real_name = await _read_real_name(name);

    return (name: name, gid: local.gid, real_name: real_name);
  }

  @override
  Future<Set<int>> group_ids(String username) async {
    _validate_short_name(username);

    final output = await _execute(_id, ['-G', username]);

    if (output.isEmpty) {
      throw DarwinDirectoryServicesException(
        'No group identifiers returned for $username.',
      );
    }

    return Set<int>.unmodifiable(
      output.split(RegExp(r'\s+')).map(_parse_identifier),
    );
  }

  @override
  Future<void> create_group({
    required String name,
    required String real_name,
  }) async {
    _require_administrator();
    _validate_short_name(name);

    if (real_name.trim().isEmpty ||
        real_name.contains('\u0000') ||
        real_name.contains('\n') ||
        real_name.contains('\r')) {
      throw const DarwinDirectoryServicesException(
        'Invalid group display name.',
      );
    }

    if (await resolve_group(name) != null) {
      throw DarwinDirectoryServicesException(
        'Refusing to replace existing group $name.',
      );
    }

    // Do not supply a numeric GID. Directory Services owns
    // allocation of the new group's native identifier.
    //
    // Do not disable interactive replacement verification.
    // Existing group records must never be deliberately replaced.
    await _execute(_dseditgroup, [
      '-o',
      'create',
      '-n',
      _local_node,
      '-r',
      real_name,
      name,
    ]);
  }

  @override
  Future<void> add_member({
    required DarwinGroupIdentity group,
    required DarwinUserIdentity user,
  }) async {
    _require_administrator();

    final current_user = await resolve_user(user.name);
    final current_group = await resolve_group(group.name);

    if (current_user != user || current_group != group) {
      throw const DarwinDirectoryServicesException(
        'User or group identity changed before mutation.',
      );
    }

    if (user.uid == _administrator_uid) {
      throw const DarwinDirectoryServicesException(
        'The administrator account cannot be authorized as a host user.',
      );
    }

    if ((await group_ids(user.name)).contains(group.gid)) {
      return;
    }

    await _execute(_dseditgroup, [
      '-o',
      'edit',
      '-n',
      _local_node,
      '-a',
      user.name,
      '-t',
      'user',
      group.name,
    ]);
  }

  @override
  Future<Map<String, String>> local_home_paths() async {
    final output = await _execute(_dscl, [
      _local_node,
      '-list',
      '/Users',
      'NFSHomeDirectory',
    ]);
    if (output.isEmpty) {
      throw const DarwinDirectoryServicesException(
        'Local user enumeration returned no records.',
      );
    }
    final homes = <String, String>{};
    for (final line in output.split('\n')) {
      final match = RegExp(r'^([^ \t]+)[ \t]+(.+)$')
          .firstMatch(line.trimRight());
      if (match == null) {
        throw const DarwinDirectoryServicesException(
          'Unexpected local account home record.',
        );
      }
      final name = match.group(1)!;
      final home = match.group(2)!;
      _validate_short_name(name);
      if (homes.containsKey(name) ||
          !home.startsWith('/') ||
          home.codeUnits.any((unit) => unit < 32 || unit == 127) ||
          home.split('/').any((part) => part == '.' || part == '..')) {
        throw DarwinDirectoryServicesException(
          'Unusable local home record for $name.',
        );
      }
      homes[name] = home;
    }
    return homes;
  }

  @override
  Future<DarwinUserIdentity> resolve_uid(int uid) async {
    final output = await _execute(_dscacheutil, [
      '-q',
      'user',
      '-a',
      'uid',
      '$uid',
    ]);
    final names = RegExp(
      r'^name:[ \t]*(\S+)[ \t]*$',
      multiLine: true,
    ).allMatches(output);
    if (names.length == 1) {
      final user = await resolve_user(names.single.group(1)!);
      if (user.uid == uid && uid > 0) return user;
    }
    throw DarwinDirectoryServicesException(
      'Cannot confirm native account for UID $uid.',
    );
  }

  @override
  Future<List<DarwinUserIdentity>> group_members(
    DarwinGroupIdentity group,
  ) async {
    if (await resolve_group(group.name) != group) {
      throw DarwinDirectoryServicesException(
        'Group identity changed: ${group.name}.',
      );
    }

    final primary_users = await _execute(_dscl, [
      _local_node,
      '-search',
      '/Users',
      'PrimaryGroupID',
      '${group.gid}',
    ]);
    if (primary_users.isNotEmpty) {
      throw DarwinDirectoryServicesException(
        'Cannot retire ${group.name}: a local account uses it as its primary group.',
      );
    }
    final record = await _execute(_dscl, [
      _local_node,
      '-read',
      '/Groups/${group.name}',
    ]);
    List<String> attribute(String name) {
      final matches = record
          .split('\n')
          .where((line) => line.startsWith('$name:'));
      if (matches.isEmpty) return const [];
      final value = matches.single.substring(name.length + 1).trim();
      return value.isEmpty ? const [] : value.split(RegExp(r'\s+'));
    }

    final names = attribute('GroupMembership');
    final uuids = attribute('GroupMembers').toSet();
    if (attribute('NestedGroups').isNotEmpty ||
        attribute('GroupServices').isNotEmpty ||
        names.toSet().length != names.length ||
        uuids.length != names.length) {
      throw DarwinDirectoryServicesException(
        'Cannot account for all direct memberships in ${group.name}.',
      );
    }

    final users = <DarwinUserIdentity>[];
    for (final name in names) {
      final user = await resolve_user(name);
      final identity = await _execute(_dscl, [
        '/Search',
        '-read',
        '/Users/$name',
        'GeneratedUID',
      ]);
      const prefix = 'GeneratedUID:';
      if (!identity.startsWith(prefix) ||
          !uuids.remove(identity.substring(prefix.length).trim()) ||
          user.uid <= 0 ||
          !(await group_ids(name)).contains(group.gid)) {
        throw DarwinDirectoryServicesException(
          'Cannot verify ${group.name} membership for $name.',
        );
      }
      users.add(user);
    }
    return users;
  }

  @override
  Future<void> delete_group(DarwinGroupIdentity group) async {
    _require_administrator();
    await group_members(group);
    if (await resolve_group(group.name) != group) {
      throw DarwinDirectoryServicesException(
        'Group identity changed: ${group.name}.',
      );
    }
    await _execute(_dscl, [_local_node, '-delete', '/Groups/${group.name}']);
  }

  /// Enumerates local group names and their numeric identifiers.
  ///
  /// Rejects unexpected output rather than interpreting malformed
  /// records as evidence that a group does not exist.
  Future<List<({String name, int gid})>> _local_groups() async {
    final output = await _execute(_dscl, [
      _local_node,
      '-list',
      '/Groups',
      'PrimaryGroupID',
    ]);

    if (output.isEmpty) {
      throw const DarwinDirectoryServicesException(
        'Local group enumeration returned no records.',
      );
    }

    final groups = <({String name, int gid})>[];

    for (final line in output.split('\n')) {
      final match = RegExp(r'^(.+?)\s+(-?\d+)$').firstMatch(line.trim());

      if (match == null) {
        throw const DarwinDirectoryServicesException(
          'Unexpected local group record format.',
        );
      }

      groups.add((
        name: match.group(1)!,
        gid: _parse_identifier(match.group(2)!),
      ));
    }

    return groups;
  }

  /// Resolves a group through the system directory lookup mechanism.
  ///
  /// [key] identifies the lookup attribute and [value] supplies
  /// its expected value.
  ///
  /// Returns null for a successful lookup with no matching record.
  /// Rejects ambiguous or malformed results.
  Future<({String name, int gid})?> _lookup_group(
    String key,
    String value,
  ) async {
    final output = await _execute(_dscacheutil, [
      '-q',
      'group',
      '-a',
      key,
      value,
    ]);

    if (output.isEmpty) {
      return null;
    }

    final names = RegExp(
      r'^name:[ \t]*(\S+)[ \t]*$',
      multiLine: true,
    ).allMatches(output);

    final identifiers = RegExp(
      r'^gid:[ \t]*(-?\d+)[ \t]*$',
      multiLine: true,
    ).allMatches(output);

    if (names.length != 1 || identifiers.length != 1) {
      throw const DarwinDirectoryServicesException(
        'Unexpected system group lookup format.',
      );
    }

    return (
      name: names.single.group(1)!,
      gid: _parse_identifier(identifiers.single.group(1)!),
    );
  }

  /// Reads the local group's display name.
  ///
  /// Supports the single-line and continuation-line representations
  /// emitted by Directory Services.
  Future<String> _read_real_name(String name) async {
    final output = await _execute(_dscl, [
      _local_node,
      '-read',
      '/Groups/$name',
      'RealName',
    ]);

    const attribute = 'RealName:';

    if (!output.startsWith(attribute)) {
      throw const DarwinDirectoryServicesException(
        'Group display name could not be resolved.',
      );
    }

    return output.substring(attribute.length).trim();
  }

  /// Validates an explicitly supplied native short [name].
  ///
  /// Throws [DarwinDirectoryServicesException] for unsupported
  /// account names or ambiguous input.
  void _validate_short_name(String name) {
    if (!_short_name_pattern.hasMatch(name)) {
      throw DarwinDirectoryServicesException(
        'Invalid native short name: $name.',
      );
    }
  }

  /// Parses a native numeric identifier from [value].
  ///
  /// Negative values are supported because some existing macOS
  /// system group identifiers may be represented as signed values.
  int _parse_identifier(String value) {
    final identifier = int.tryParse(value);

    if (identifier == null) {
      throw const DarwinDirectoryServicesException(
        'Invalid numeric native identity.',
      );
    }

    return identifier;
  }

  /// Requires explicit execution under the administrator identity.
  ///
  /// Does not attempt authentication or privilege escalation.
  void _require_administrator() {
    if (_effective_uid() != _administrator_uid) {
      throw const DarwinDirectoryServicesException(
        'Group mutation requires administrator authorization.',
      );
    }
  }

  /// Executes [executable] with the supplied [arguments].
  ///
  /// Returns trimmed standard output on success.
  /// Native process failures and unsuccessful exit statuses
  /// propagate as operation failures.
  Future<String> _execute(String executable, List<String> arguments) async {
    final result = await _run(executable, arguments);

    if (result.exitCode != 0) {
      throw DarwinDirectoryServicesException(
        '$executable exited with ${result.exitCode}: '
        '${result.stderr.toString().trim()}',
      );
    }

    return result.stdout.toString().trim();
  }
}
