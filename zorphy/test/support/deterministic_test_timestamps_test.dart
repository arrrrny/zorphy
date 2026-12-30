import 'dart:io';

import 'package:test/test.dart';

/// Issue #1605 (TDD10): three determinism-sensitive test files must not call
/// the wall clock. Midnight/DST flake comes from `DateTime.now()` in fixtures;
/// each site is replaced with a fixed UTC instant
/// (`DateTime.utc(2026, 1, 15, 12, 0, 0)`, or a monotonic counter for temp
/// naming, per the issue). This regression test fails red while any
/// `DateTime.now(` remains in the three named files and passes green once they
/// are fixed.
///
/// The files are read from the repo root — the `zorphy` package is a
/// subdirectory of the monorepo — the same convention
/// `test/release/stacked_pr_integrity_test.dart` uses for its repo root.
/// The needle `DateTime.now(` is a strict superset of the issue's
/// `DateTime.now()` (it also catches `DateTime.now(x)` forms).
final Directory _repoRoot = Directory(
  Directory('${Directory.current.path}/..').resolveSymbolicLinksSync(),
);

const _targets = <String>[
  'zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart',
  'zorphy/test/release/stacked_pr_integrity_test.dart',
  'zorphy/test/support/project_validator_test_suite.dart',
];

void main() {
  group('issue #1605: deterministic timestamps in test fixtures', () {
    for (final rel in _targets) {
      test('$rel uses no wall-clock DateTime call', () {
        final source = File('${_repoRoot.path}/$rel').readAsStringSync();
        expect(
          source,
          isNot(contains('DateTime.now(')),
          reason:
              '$rel still calls the wall clock; replace it with a fixed UTC '
              'instant (DateTime.utc(2026, 1, 15, 12, 0, 0)) or a monotonic '
              'counter for temp naming (issue #1605).',
        );
      });
    }
  });
}
