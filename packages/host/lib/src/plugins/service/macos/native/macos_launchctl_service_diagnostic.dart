/// Fields from a structured `launchctl print` service diagnostic.
///
/// A scalar retains its full text. A block retains its interior lines,
/// including their native indentation. Each field has exactly one form.
typedef _DiagnosticField = ({String? scalar, List<String>? block});

/// Reads the shape of the tab-indented service diagnostic printed by launchd.
///
/// This parser validates boundaries and separates top-level fields from
/// block contents. The consumers decide which fields and values they trust.
///
/// Example:
/// ```dart
/// final diagnostic = MacOsLaunchctlServiceDiagnostic.read([
///   '\tstate = not running',
///   '\tactive count = 0',
/// ]);
/// print(diagnostic?.scalar('state'));
/// ```
final class MacOsLaunchctlServiceDiagnostic {
  /// Holds the parsed fields, including any repeated observations.
  MacOsLaunchctlServiceDiagnostic._(this._fields);

  /// Groups observations by top-level field name without discarding duplicates.
  final Map<String, List<_DiagnosticField>> _fields;

  /// Captures the field name and printed value after one leading tab.
  static final _top_level_field = RegExp(r'^\t([a-z][a-z0-9 ()/-]*) = (.*)$');

  /// Captures a nested key and value separated by an observed assignment form.
  static final _nested_entry = RegExp(r'^(.+?) (?:=|=>) (.*)$');

  /// Recognizes the observed bare descriptor record inside a socket block.
  static final _socket_descriptor = RegExp(r'^[0-9]+ \(no bytes to read\)$');

  /// Reads [body] after the caller validates the service's outer boundaries.
  ///
  /// Returns null for misplaced lines, unclosed blocks, unsupported
  /// indentation or duplicate nested keys. Repeated top-level fields are
  /// preserved so consumers can assess their own evidence independently.
  static MacOsLaunchctlServiceDiagnostic? read(List<String> body) {
    final fields = <String, List<_DiagnosticField>>{};
    for (var index = 0; index < body.length; index++) {
      final line = body[index];
      if (line.isEmpty) {
        continue;
      }

      final match = _top_level_field.firstMatch(line);
      if (match == null || _has_control_character(line)) {
        return null;
      }

      final name = match[1]!;
      if (name.trimRight() != name) {
        return null;
      }

      final value = match[2]!;
      final values = fields.putIfAbsent(name, () => []);
      if (value != '{') {
        values.add((scalar: value, block: null));
        continue;
      }

      final closing = _block_end(body, index, name: name);
      if (closing == null) {
        return null;
      }
      values.add((scalar: null, block: body.sublist(index + 1, closing)));
      index = closing;
    }
    return MacOsLaunchctlServiceDiagnostic._(fields);
  }

  /// Names of all top-level fields found in this diagnostic.
  Iterable<String> get names => _fields.keys;

  /// Whether any top-level name has more than one observation.
  bool get has_duplicates => _fields.values.any((values) => values.length > 1);

  /// Returns a unique scalar field, or null if absent, ambiguous or a block.
  String? scalar(String name) => _unique(name)?.scalar;

  /// Returns a unique block body, or null if absent, ambiguous or a scalar.
  List<String>? block(String name) => _unique(name)?.block;

  /// Reads arguments in order, removing only the two structural tabs.
  List<String>? get arguments =>
      block('arguments')?.map((line) => line.substring(2)).toList();

  /// Returns the single observation for [name], regardless of its shape.
  _DiagnosticField? _unique(String name) {
    final values = _fields[name];
    return values != null && values.length == 1 ? values.single : null;
  }

  /// Finds the closing line for the block [name] starting at index [open].
  ///
  /// Arguments are printed as raw lines and may contain brace characters.
  /// Only the list's own indentation can close an argument block. Structured
  /// blocks require unique keys within each block.
  static int? _block_end(List<String> body, int open, {required String name}) {
    final arguments = name == 'arguments';

    // Each set tracks keys in one open block. The number of open blocks
    // determines the indentation required to close the innermost block.
    final entry_names = [<String>{}];
    for (var index = open + 1; index < body.length; index++) {
      final line = body[index];
      if (!arguments && line.isEmpty) {
        continue;
      }
      if (_has_control_character(line)) {
        return null;
      }

      final indentation = '\t' * entry_names.length;
      if (line == '$indentation}') {
        entry_names.removeLast();
        if (entry_names.isEmpty) {
          return index;
        }
        continue;
      }

      final inner_indentation = '$indentation\t';
      if (!_is_content_at(line, inner_indentation)) {
        return null;
      }
      if (arguments) {
        continue;
      }

      final content = line.substring(inner_indentation.length);
      final entry = _nested_entry.firstMatch(content);
      if (entry == null) {
        // A socket's diagnostic may list file descriptors as bare records.
        if (name == 'sockets' && _socket_descriptor.hasMatch(content)) {
          continue;
        }
        return null;
      }

      final key = entry[1]!;
      if (key.trimRight() != key || !entry_names.last.add(key)) {
        return null;
      }
      if (entry[2] == '{') {
        entry_names.add(<String>{});
      }
    }
    return null;
  }

  /// Checks the exact indentation of a nonempty diagnostic record.
  ///
  /// An extra tab or space before content would make its nesting ambiguous.
  static bool _is_content_at(String line, String indentation) =>
      line.startsWith(indentation) &&
      line.length > indentation.length &&
      !line[indentation.length].startsWith(RegExp(r'[ \t]'));

  /// Allows structural tabs but rejects invisible control characters.
  static bool _has_control_character(String line) =>
      line.codeUnits.any((unit) => (unit < 32 && unit != 9) || unit == 127);
}
