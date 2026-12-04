@TestOn('mac-os')
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:rudra_platform_macos/rudra_platform_macos.dart';
import 'package:test/test.dart';

/// Native directory acquisition signature.
typedef _OpenNative = Int32 Function(Pointer<Utf8>, Int32);

/// Dart representation of native directory acquisition.
typedef _OpenDart = int Function(Pointer<Utf8>, int);

/// Native descriptor closure signature.
typedef _CloseNative = Int32 Function(Int32);

/// Dart representation of descriptor closure.
typedef _CloseDart = int Function(int);

/// Darwin read-only directory acquisition flags.
const _directory_flags = 0x00100000 | 0x01000000;

/// Verifies descriptor-relative Darwin metadata acquisition.
void main() {
  group('Darwin descriptor-relative metadata', () {
    late Directory fixture;
    late DarwinLStat native;
    late int descriptor;

    final library = DynamicLibrary.process();

    final open = library.lookupFunction<_OpenNative, _OpenDart>('open');

    final close = library.lookupFunction<_CloseNative, _CloseDart>('close');

    setUp(() async {
      fixture = await Directory.systemTemp.createTemp(
        'rudra_relative_metadata_',
      );

      native = DarwinLStat();

      final path = fixture.path.toNativeUtf8(allocator: calloc);

      try {
        descriptor = open(path, _directory_flags);
      } finally {
        calloc.free(path);
      }

      expect(descriptor, greaterThanOrEqualTo(0));
    });

    tearDown(() async {
      try {
        expect(close(descriptor), 0);
      } finally {
        await fixture.delete(recursive: true);
      }
    });

    test('descriptor metadata matches pathname metadata', () {
      final direct = native.inspect(fixture.path);

      final relative = native.inspect_descriptor(
        descriptor,
        path: fixture.path,
      );

      expect(relative.is_same_entry(direct), isTrue);
      expect(relative.type, DarwinFileType.directory);
      expect(relative.permissions, direct.permissions);
    });

    test('relative inspection preserves regular-file metadata', () async {
      final file = File('${fixture.path}/example.txt');

      await file.writeAsString('Rudra');

      final direct = native.inspect(file.path);

      final relative = native.inspect_relative(
        descriptor,
        'example.txt',
        path: file.path,
      );

      expect(relative.is_same_entry(direct), isTrue);
      expect(relative.type, DarwinFileType.regular_file);
      expect(relative.logical_size_bytes, direct.logical_size_bytes);
      expect(relative.allocated_blocks, direct.allocated_blocks);
    });

    test('relative inspection does not follow symbolic links', () async {
      final target = File('${fixture.path}/original.txt');

      await target.writeAsString('Rudra');

      final link = Link('${fixture.path}/shortcut');

      await link.create('original.txt');

      final relative = native.inspect_relative(
        descriptor,
        'shortcut',
        path: link.path,
      );

      expect(relative.type, DarwinFileType.symbolic_link);

      expect(relative.is_same_entry(native.inspect(target.path)), isFalse);

      expect(relative.is_same_entry(native.inspect(link.path)), isTrue);
    });

    test('relative inspection observes dangling links', () async {
      final link = Link('${fixture.path}/dangling');

      await link.create('missing-target');

      final relative = native.inspect_relative(
        descriptor,
        'dangling',
        path: link.path,
      );

      expect(relative.type, DarwinFileType.symbolic_link);
    });

    test('rejects relative components that could escape the descriptor', () {
      for (final name in [
        '',
        '.',
        '..',
        '../other',
        '/private/tmp',
        'directory/file',
      ]) {
        expect(
          () => native.inspect_relative(descriptor, name, path: fixture.path),
          throwsArgumentError,
        );
      }
    });

    test('rejects process-relative descriptor substitution', () {
      expect(
        () => native.inspect_relative(-2, 'example.txt', path: fixture.path),
        throwsArgumentError,
      );
    });

    test('reports native failure for missing immediate entries', () {
      expect(
        () => native.inspect_relative(
          descriptor,
          'missing',
          path: '${fixture.path}/missing',
        ),
        throwsA(
          isA<FileSystemException>().having(
            (error) => error.osError?.errorCode,
            'errno',
            2,
          ),
        ),
      );
    });
  });
}
