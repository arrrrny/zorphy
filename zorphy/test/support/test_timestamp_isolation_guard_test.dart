// Scope-aware regression guard for wall-clock test isolation (issue #1671).
//
// Replaces the blanket "no DateTime.now in three files" regression from
// fix/issue-1605: that blanket replacement was over-broad — it fixed four
// isolation-only temp-name sites but also replaced two load-bearing references
// (stacked_pr_integrity_test.dart's live merged-PR date window and
// project_validator_test_suite.dart's source/generated mtime seam), which made
// those tests false-red or false-green.
//
// This guard pins the SAFE replacements and explicitly EXEMPTS the
// load-bearing references:
//   1. Isolation-only sites — the temp-name sites in more_tools_test.dart are
//      the only wall-clock uses in that file and all are isolation-only, so
//      the whole file must be wall-clock free (deterministic UTC or monotonic
//      counters).
//   2. Load-bearing references — stacked_pr_integrity_test.dart (live date
//      window for SWEEP_DAYS) and project_validator_test_suite.dart (fresh/stale
//      mtime seam) MUST retain a live DateTime.now reference. A blanket fixed-UTC
//      replacement there would make them false-red or false-green, so they are
//      exempt from the no-wall-clock rule and asserted to still be live.
//
// The load-bearing files accept a live reference OR an injected clock seam;
// this PR retains the live references, so the guard asserts `DateTime.now(`.
// If a clock seam is introduced later, update those two assertions to accept
// the seam (issue #1671 acceptance allows either).

import 'dart:io';

import 'package:test/test.dart';

// Tests run from the zorphy/ package directory; the monorepo root is its parent.
final Directory _packageDir = Directory('${Directory.current.path}/..');
final String _repoRoot = _packageDir.resolveSymbolicLinksSync();

// Isolation-only: every DateTime.now in this file is a temp-name site.
const _isolationFile = 'zorphy/test/mcp/zorphy_mcp_server/more_tools_test.dart';

// Load-bearing: wall-clock behavior is REQUIRED (live date window / mtime seam).
const _loadBearingFiles = <String>[
  'zorphy/test/release/stacked_pr_integrity_test.dart',
  'zorphy/test/support/project_validator_test_suite.dart',
];

void main() {
  group('issue #1671: scoped wall-clock test isolation', () {
    test(
      'isolation-only temp names in more_tools_test.dart use no wall clock',
      () {
        final source = File('$_repoRoot/$_isolationFile').readAsStringSync();
        expect(
          source,
          isNot(contains('DateTime.now(')),
          reason:
              'more_tools_test.dart holds only isolation-only temp-name sites; '
              'they must use deterministic UTC instants or monotonic counters, '
              'never the wall clock (issue #1671).',
        );
      },
    );

    for (final rel in _loadBearingFiles) {
      test('$rel retains a live wall-clock reference (exempt, not replaced)', () {
        final source = File('$_repoRoot/$rel').readAsStringSync();
        expect(
          source,
          contains('DateTime.now('),
          reason:
              '$rel is load-bearing (live merged-PR date window / source-'
              'generated mtime seam) and must retain wall-clock or '
              'injected-clock behavior — a blanket fixed-UTC replacement here '
              'would make it false-red or false-green (issue #1671). Exempt '
              'from the no-wall-clock rule.',
        );
      });
    }
  });
}
