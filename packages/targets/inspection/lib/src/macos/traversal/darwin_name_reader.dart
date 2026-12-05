import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:rudra_target_contracts/rudra_target_contracts.dart';

/// Darwin attribute request structure from sys/attr.h.
final class _DarwinAttributeList extends Struct {
  /// Number of attribute bitmap groups.
  @Uint16()
  external int bitmap_count;

  /// Reserved alignment field.
  @Uint16()
  external int reserved;

  /// Common filesystem attributes.
  @Uint32()
  external int common;

  /// Volume attributes.
  @Uint32()
  external int volume;

  /// Directory attributes.
  @Uint32()
  external int directory;

  /// File attributes.
  @Uint32()
  external int file;

  /// Fork attributes.
  @Uint32()
  external int fork;
}

/// Native C ABI for descriptor-relative attribute acquisition.
typedef _GetAttrListAtNative = Int32 Function(
  Int32,
  Pointer<Utf8>,
  Pointer<_DarwinAttributeList>,
  Pointer<Void>,
  Size,
  Uint64,
);

/// Dart representation of native attribute acquisition.
typedef _GetAttrListAtDart = int Function(
  int,
  Pointer<Utf8>,
  Pointer<_DarwinAttributeList>,
  Pointer<Void>,
  int,
  int,
);

/// Native C ABI for observing errno.
typedef _ErrnoNative = Pointer<Int32> Function();

/// Dart representation of the errno accessor.
typedef _ErrnoDart = Pointer<Int32> Function();

/// Obtains native filesystem name evidence for immediate declarations.
///
/// Requests only name and returned-attribute information.
/// Symbolic-link destinations are not followed.
///
/// The returned name provides native spelling evidence, not
/// permanent filesystem identity or atomic namespace guarantees.
///
/// Supply an open native parent directory descriptor on macOS.
///
/// ```dart
/// import 'package:rudra_target_inspection/src/macos/traversal/darwin_name_reader.dart';
///
/// void read_name(int descriptor) {
///   final reader = DarwinNameReader(); // returns: DarwinNameReader
///
///   final name = reader.read_name(
///     descriptor,
///     'projects',
///     path: '/workspace/projects',
///   ); // returns: the observed matching native name or null when absent
/// }
/// ```
final class DarwinNameReader {
  /// Creates the native name attribute reader.
  ///
  /// Throws [UnsupportedError] outside macOS.
  /// Construction performs no filesystem operations.
  DarwinNameReader() {
    if (!Platform.isMacOS) {
      throw UnsupportedError('Darwin name inspection requires macOS.');
    }
  }

  /// Darwin ATTR_BIT_MAP_COUNT.
  static const _bitmap_count = 5;

  /// Darwin ATTR_CMN_NAME.
  static const _attribute_name = 0x00000001;

  /// Darwin ATTR_CMN_RETURNED_ATTRS.
  static const _attribute_returned = 0x80000000;

  /// Darwin FSOPT_NOFOLLOW.
  static const _no_follow = 0x00000001;

  /// Darwin ENOENT.
  static const _not_found = 2;

  /// Bounded native attribute response capacity.
  static const _buffer_capacity = 4096;

  /// Byte offset of the returned common-attribute bitmap.
  static const _returned_common_offset = 4;

  /// Byte offset of attrreference after length and attribute set.
  static const _reference_offset = 24;

  /// Native attrreference byte length.
  static const _reference_size = 8;

  /// Immediate component validation.
  static const _semantics = PosixTargetPathSemantics();

  /// Native process symbol library.
  late final DynamicLibrary _library = DynamicLibrary.process();

  /// Bound descriptor-relative native attribute operation.
  late final _GetAttrListAtDart _get_attributes = _library
      .lookupFunction<_GetAttrListAtNative, _GetAttrListAtDart>(
        'getattrlistat',
      );

  /// Bound native errno accessor.
  late final _ErrnoDart _errno = _library
      .lookupFunction<_ErrnoNative, _ErrnoDart>('__error');

  /// Reads native name evidence for [name] relative to [descriptor].
  ///
  /// [path] supplies diagnostic context only.
  ///
  /// Returns null when the entry does not exist.
  /// Returns the native name when the required attribute is available.
  ///
  /// Invalid input, unsupported attributes, malformed responses
  /// and other native failures propagate explicitly.
  String? read_name(int descriptor, String name, {required String path}) {
    _semantics.validate_component(name);

    if (descriptor < 0) {
      throw ArgumentError('Expected an established descriptor.');
    }

    final request = calloc<_DarwinAttributeList>();
    final buffer = calloc<Uint8>(_buffer_capacity);
    final native_name = name.toNativeUtf8(allocator: calloc);

    try {
      request.ref.bitmap_count = _bitmap_count;
      request.ref.common = _attribute_name | _attribute_returned;

      final result = _get_attributes(
        descriptor,
        native_name,
        request,
        buffer.cast<Void>(),
        _buffer_capacity,
        _no_follow,
      );

      if (result != 0) {
        final error_number = _errno().value;

        if (error_number == _not_found) {
          return null;
        }

        throw FileSystemException(
          'Native name inspection failed.',
          path,
          OSError('getattrlistat', error_number),
        );
      }

      return _decode_name(buffer.asTypedList(_buffer_capacity), path);
    } finally {
      calloc.free(native_name);
      calloc.free(buffer);
      calloc.free(request);
    }
  }

  /// Validates and decodes a native name attribute response.
  ///
  /// Unsupported attributes and malformed offsets must not
  /// produce fabricated spelling evidence.
  String _decode_name(Uint8List bytes, String path) {
    final data = ByteData.sublistView(bytes);
    final length = data.getUint32(0, Endian.host);

    if (length < _reference_offset + _reference_size || length > bytes.length) {
      throw _invalid_response(path);
    }

    final returned = data.getUint32(_returned_common_offset, Endian.host);

    if ((returned & _attribute_name) == 0) {
      throw _invalid_response(path);
    }

    // Darwin attrreference offsets are relative to the
    // attrreference structure itself, not the buffer start.
    final start =
        _reference_offset + data.getInt32(_reference_offset, Endian.host);

    final name_length = data.getUint32(_reference_offset + 4, Endian.host);

    final end = start + name_length;

    if (start < _reference_offset + _reference_size ||
        name_length < 2 ||
        end > length ||
        bytes[end - 1] != 0) {
      throw _invalid_response(path);
    }

    try {
      final name = utf8.decode(
        bytes.sublist(start, end - 1),
        allowMalformed: false,
      );

      _semantics.validate_component(name);

      return name;
    } on FormatException {
      throw _invalid_response(path);
    } on ArgumentError {
      throw _invalid_response(path);
    }
  }

  /// Constructs an explicit failure for unusable native name evidence.
  FileSystemException _invalid_response(String path) {
    return FileSystemException(
      'Native filesystem name evidence is unavailable or invalid.',
      path,
    );
  }
}
