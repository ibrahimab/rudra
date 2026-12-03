/// Shared Darwin metadata, identity, runtime locations and native
/// operating-system capabilities used by Rudra.
library;

export 'src/filesystem/darwin_delete_protection_acl.dart'
    show darwin_has_only_delete_protection_acl;

export 'src/filesystem/darwin_flock.dart'
    show DarwinFlock, DarwinLockMode, DarwinLockFilePolicy;

export 'src/filesystem/darwin_lstat.dart'
    show
        DarwinLStat,
        DarwinSecuritySnapshot,
        DarwinStatSnapshot,
        DarwinTimestamp;

export 'src/filesystem/darwin_mode.dart' show DarwinFileType, DarwinMode;

export 'src/identity/darwin_directory_services.dart'
    show
        DarwinDirectoryServices,
        DarwinDirectoryServicesException,
        DarwinGroupIdentity,
        DarwinProcessRunner,
        DarwinUserIdentity;

export 'src/identity/darwin_identity.dart'
    show macos_effective_uid, macos_user_id;

export 'src/resources/macos_resource_layout.dart' show MacOsResourceLayout;

export 'src/resources/macos_runtime_validation.dart'
    show MacOsRuntimeValidation;

/// Native account home directory resolution.
export 'src/identity/darwin_home_directory.dart' show DarwinHomeDirectory;
