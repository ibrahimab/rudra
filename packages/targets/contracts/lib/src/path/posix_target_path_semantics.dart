import 'dart:convert';

import '../target_path.dart';
import 'target_path_semantics.dart';

/// Implements strict lexical POSIX filesystem path semantics.
///
/// Path components preserve their original spelling.
///
/// Relative paths, repeated separators and ambiguous traversal
/// components are rejected rather than silently normalized.
///
/// Case equivalence, Unicode equivalence and filesystem aliases
/// require separate native verification.
///
/// Example:
/// ```dart
/// import 'package:rudra_target_contracts/rudra_target_contracts.dart';
///
/// void main() {
///   const semantics = PosixTargetPathSemantics(); // returns: PosixTargetPathSemantics
///
///   assert(
///     semantics.is_ancestor(
///       TargetPath('/workspace/app'),
///       TargetPath('/workspace/app/src'),
///     ),
///   ); // expected: true
///
///   assert(
///     !semantics.is_ancestor(
///       TargetPath('/workspace/app'),
///       TargetPath('/workspace/application'),
///     ),
///   ); // expected: true
/// }
/// ```
final class PosixTargetPathSemantics implements TargetPathSemantics {
  /// Creates stateless POSIX path semantics.
  ///
  /// Construction performs no filesystem operations.
  const PosixTargetPathSemantics();

  /// Identifies the exact-spelling POSIX lexical policy.
  @override
  String get identifier => 'posix-exact-v1';

  /// Returns the validated components of an absolute [path].
  @override
  List<String> components(TargetPath path) {
    final value = path.value;

    if (!value.startsWith('/')) {
      throw ArgumentError.value(
        value,
        'path',
        'Expected an absolute POSIX path.',
      );
    }

    if (value == '/') {
      return const [];
    }

    final result = value.substring(1).split('/');

    for (final component in result) {
      validate_component(component);
    }

    return List<String>.unmodifiable(result);
  }

  /// Rejects components that cannot be addressed unambiguously.
  @override
  void validate_component(String name) {
    if (_is_invalid_component(name)) {
      throw ArgumentError.value(
        name,
        'name',
        'Invalid POSIX filesystem component.',
      );
    }
  }

  /// Compares the complete components of two absolute paths.
  @override
  bool is_same_path(TargetPath first, TargetPath second) {
    final first_components = components(first);
    final second_components = components(second);

    return first_components.length == second_components.length &&
        _starts_with(second_components, first_components);
  }

  /// Determines strict ancestry using complete path components.
  @override
  bool is_ancestor(TargetPath ancestor, TargetPath descendant) {
    final parent_components = components(ancestor);
    final child_components = components(descendant);

    return parent_components.length < child_components.length &&
        _starts_with(child_components, parent_components);
  }

  /// Returns the validated relative components of [path].
  @override
  List<String> relative_components(TargetPath base, TargetPath path) {
    final base_components = components(base);
    final path_components = components(path);

    if (!_starts_with(path_components, base_components)) {
      throw ArgumentError.value(
        path.value,
        'path',
        'Path lies outside the requested base.',
      );
    }

    return List<String>.unmodifiable(
      path_components.skip(base_components.length),
    );
  }

  /// Constructs an absolute immediate child path.
  @override
  TargetPath child(TargetPath parent, String name) {
    components(parent);
    validate_component(name);

    return TargetPath(parent.value == '/' ? '/$name' : '${parent.value}/$name');
  }

  /// Determines whether [name] has ambiguous or invalid syntax.
  ///
  /// UTF-8 round-trip validation prevents malformed Dart strings
  /// from identifying a different native filesystem entry.
  static bool _is_invalid_component(String name) {
    return name.isEmpty ||
        name == '.' ||
        name == '..' ||
        name.contains('/') ||
        name.contains('\u0000') ||
        utf8.decode(utf8.encode(name)) != name;
  }

  /// Determines whether [value] begins with all [prefix] components.
  ///
  /// Comparing components prevents textual prefix collisions,
  /// such as treating `application` as a descendant of `app`.
  static bool _starts_with(List<String> value, List<String> prefix) {
    if (prefix.length > value.length) {
      return false;
    }

    for (var index = 0; index < prefix.length; index++) {
      if (value[index] != prefix[index]) {
        return false;
      }
    }

    return true;
  }
}
