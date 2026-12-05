/// Read-only macOS filesystem inspection adapter for Rudra.
///
/// @docImport 'src/macos/mac_os_target_inspector.dart' show MacOsTargetInspector;
///
/// Implements the platform-independent [TargetInspector] contract
/// using native Darwin filesystem operations.
///
/// Supported operations:
/// - [MacOsTargetInspector.capabilities_for]: Discover inspection
///   capabilities applicable to a filesystem location.
/// - [MacOsTargetInspector.inspect]: Inspect one filesystem entry
///   without following its final symbolic link.
/// - [MacOsTargetInspector.list_directory]: Lazily enumerate the
///   immediate children of a directory.
/// - [MacOsTargetInspector.read_symbolic_link]: Read a symbolic
///   link's stored destination without resolving it.
///
/// The adapter reports filesystem observations only.
///
/// It does not:
/// - Recursively traverse directories.
/// - Calculate aggregate directory sizes.
/// - Estimate recoverable disk space.
/// - Make cleanup or deletion decisions.
/// - Modify or delete filesystem contents.
///
/// Important limitations:
/// - Requires a supported 64-bit macOS environment.
/// - Intermediate symbolic links may still be traversed.
/// - Filesystem observations are not atomic snapshots.
/// - Directory contents may change during enumeration.
/// - Filesystem metadata may be incomplete or unavailable.
/// - Inspection does not establish session-root containment.
///
/// Native errors are translated into platform-independent
/// [TargetInspectionException] values.
///
/// The SDK remains responsible for recursive traversal,
/// aggregation, session management, and cleanup safety.
///
/// Run on macOS against an existing readable directory. This inspects the
/// entry and its capability evidence without enumerating its children.
///
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
/// import 'package:rudra_target_inspection/rudra_target_inspection.dart';
///
/// Future<void> main() async {
///   final TargetInspector inspector = MacOsTargetInspector(); // returns: MacOsTargetInspector
///   final path = TargetPath('/private/tmp'); // returns: TargetPath
///   print((await inspector.inspect(path)).kind);
///   // prints: the observed kind of the selected directory
///   print((await inspector.capabilities_for(path)).statuses);
///   // prints: the feature statuses available for the selected path
/// }
/// ```
///
/// No cleanup execution functionality is exposed by this package.
library;

import 'package:rudra_target_contracts/rudra_target_contracts.dart';

export 'src/macos/mac_os_target_inspector.dart';
export 'src/macos/traversal/mac_os_target_traversal.dart';
