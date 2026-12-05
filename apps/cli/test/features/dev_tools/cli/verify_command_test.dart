import 'package:test/test.dart';

import 'package:rudra_cli/src/features/dev_tools/cli/verify_command.dart';

/// Verifies development verification target resolution.
void main() {
  test('resolves all to the complete workspace', () {
    expect(resolve_verify_target('all'), isNull);
  });

  test('resolves all supported package aliases', () {
    expect(resolve_verify_target('sqlite'), 'rudra_persistence_sqlite');
    expect(resolve_verify_target('sdk'), 'rudra_sdk');
    expect(resolve_verify_target('cli'), 'rudra_cli');
    expect(resolve_verify_target('macos'), 'rudra_target_inspection');
    expect(resolve_verify_target('contracts'), 'rudra_target_contracts');
    expect(resolve_verify_target('scope'), 'rudra_scope');
    expect(resolve_verify_target('tree_shaking'), 'rudra_tree_shaking');
    expect(resolve_verify_target('traversal'), 'rudra_traversal');
    expect(resolve_verify_target('platform_macos'), 'rudra_platform_macos');
  });

  test('preserves full workspace package names', () {
    expect(
      resolve_verify_target('rudra_persistence_sqlite'),
      'rudra_persistence_sqlite',
    );
  });

  test('passes unknown names to workspace validation', () {
    expect(resolve_verify_target('unknown'), 'unknown');
  });
}
