/// Fields from a structured `launchctl print` service diagnostic.
///
/// A scalar retains its full text. A block retains its interior lines,
/// including indentation, and records whether its entries are structured.
typedef _DiagnosticField = ({
  String? scalar,
  List<String>? block,
  bool structured,
});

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
  /// Holds the parsed fields and their ambiguity markers.
  MacOsLaunchctlServiceDiagnostic._(this._fields);

  /// Stores null for a name with multiple top-level observations.
  final Map<String, _DiagnosticField?> _fields;

  /// Captures the field name and printed value after one leading tab.
  static final _top_level_field = RegExp(r'^\t(\S.*?) = (.*)$');

  /// Captures a nested key and value separated by an observed assignment form.
  static final _nested_entry = RegExp(r'^(.+?) (?:=|=>) (.*)$');

  /// Recognizes the observed bare descriptor record inside a socket block.
  static final _socket_descriptor = RegExp(r'^[0-9]+ \(no bytes to read\)$');

  /// Reads [body] after the caller validates the service's outer boundaries.
  ///
  /// Returns null for misplaced lines, unclosed blocks or unsupported
  /// indentation. Repeated fields are marked ambiguous for consumers
  /// that require them.
  static MacOsLaunchctlServiceDiagnostic? read(List<String> body) {
    final fields = <String, _DiagnosticField?>{};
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
      final _DiagnosticField field;
      if (value == '{') {
        final closing = _block_end(body, index, name: name);
        if (closing == null) {
          return null;
        }

        field = (
          scalar: null,
          block: body.sublist(index + 1, closing.index),
          structured: closing.structured,
        );
        index = closing.index;
      } else {
        field = (scalar: value, block: null, structured: false);
      }
      fields[name] = fields.containsKey(name) ? null : field;
    }
    return MacOsLaunchctlServiceDiagnostic._(fields);
  }

  /// Whether [name] appears at the top level, including ambiguous fields.
  bool has_field(String name) => _fields.containsKey(name);

  /// Returns a unique scalar whose printed value has no surrounding padding.
  ///
  /// Returns null when the field is absent, ambiguous, padded or a block.
  String? scalar(String name) {
    final value = _fields[name]?.scalar;
    return value?.trim() == value ? value : null;
  }

  /// Returns a unique block body, or null if absent, ambiguous or a scalar.
  List<String>? block(String name) => _fields[name]?.block;

  /// Returns a unique block with recognized entries and no duplicate keys.
  List<String>? structured_block(String name) {
    final field = _fields[name];
    return field?.structured == true ? field?.block : null;
  }

  /// Reads arguments in order, removing only the two structural tabs.
  List<String>? get arguments =>
      block('arguments')?.map((line) => line.substring(2)).toList();

  /// Finds the closing line and records whether entries are interpretable.
  ///
  /// Arguments are printed as raw lines and may contain brace characters.
  /// A balanced incidental block can contain opaque records. A consumer
  /// interpreting the entries must establish their shape and uniqueness.
  static ({int index, bool structured})? _block_end(
    List<String> body,
    int open, {
    required String name,
  }) {
    final arguments = name == 'arguments';
    var structured = !arguments;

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
          return (index: index, structured: structured);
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
      if (content == '}') {
        return null;
      }
      final entry = _nested_entry.firstMatch(content);
      if (entry == null) {
        // A socket's diagnostic may list file descriptors as bare records.
        if (name != 'sockets' || !_socket_descriptor.hasMatch(content)) {
          structured = false;
        }
        continue;
      }

      final key = entry[1]!;
      if (key.trimRight() != key || !entry_names.last.add(key)) {
        structured = false;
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
