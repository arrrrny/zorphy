import 'dart:io';

import 'package:test/test.dart';

/// Proof-layer deliberate-mutant completeness gate (issue #415, mechanism 2).
///
/// The mutation scope (`test/runtime/`) is driven to a hard automated gate
/// (`mutation_gate_test.dart` + `scripts/mutation_gate.sh`); the PROOF layer
/// (`test/emission/`, `test/generation/`, `test/golden/`, AOT golden) is
/// mutation-intractable (each run spawns `dart compile exe` / `build_runner`),
/// so its assurance is a DELIBERATE-MUTANT procedure: for every behavior the
/// proof layer owns, a named mutant is applied and the killing test cited,
/// recorded per behavior in
/// `specs/142-v3-0-0-refactor/tdd/verification.md` §4.
///
/// This test makes that table mechanically complete — the same style as
/// `tdd_backfill_completeness_test.dart`: a proof-layer behavior with no
/// deliberate-mutant row (or a row that does not cite its killing test) fails
/// CI instead of silently drifting. The rows in verification.md §4 ARE the
/// proof: each cited test is the evaluated golden/emission assertion that
/// kills the named mutant.
///
/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory(
  '${Directory.current.path}/..',
).resolveSymbolicLinksSync();

/// Every proof-layer behavior and the killing test that owns it. A behavior is
/// "covered" only when verification.md §4 carries one deliberate-mutant row
/// naming BOTH the behavior id and this test file.
const _proofLayerBehaviors = <String, String>{
  'PL-1 boundary-codec-scalars':
      'test/golden/boundary_codec_golden_test.dart',
  'PL-2 boundary-codec-enums': 'test/generation/enum_wire_boundary_test.dart',
  'PL-3 patch-standalone-emission': 'test/golden/patch_golden_test.dart',
  'PL-4 patch-polymorphic-emission':
      'test/golden/polymorphic_patch_golden_test.dart',
  'PL-5 mock-seeder-kinds': 'test/golden/mock_data_golden_test.dart',
  'PL-6 archetype-composer': 'test/golden/archetype_composer_golden_test.dart',
  'PL-7 enum-wire-golden': 'test/golden/enum_wire_golden_test.dart',
  'PL-8 json-alias-emission': 'test/emission/json_alias_golden_test.dart',
};

void main() {
  group('proof-layer deliberate-mutant completeness (issue #415)', () {
    test('every proof-layer behavior has a deliberate-mutant row citing its '
        'killing test', () {
      final verification = File(
        '$_repoRoot/specs/142-v3-0-0-refactor/tdd/verification.md',
      );
      expect(
        verification.existsSync(),
        isTrue,
        reason:
            'required TDD artifact missing: '
            'specs/142-v3-0-0-refactor/tdd/verification.md',
      );
      final text = verification.readAsStringSync();

      // The §4 section only: rows before "## 4." belong to other sections and
      // rows after the NEXT level-two heading belong to §5+, so neither may
      // satisfy a proof-layer row. Bound the slice at the next "## " heading.
      final section4Start = text.indexOf('## 4.');
      expect(
        section4Start,
        isNot(-1),
        reason: 'verification.md must carry a "## 4." mutation section',
      );
      final afterSection4 = text.substring(section4Start);
      final nextHeading = afterSection4.indexOf('\n## ', 1);
      final section4 = nextHeading == -1
          ? afterSection4
          : afterSection4.substring(0, nextHeading);

      final missing = <String>[
        for (final entry in _proofLayerBehaviors.entries)
          if (!_hasRow(section4, entry.key, entry.value)) entry.key,
      ];
      expect(
        missing,
        isEmpty,
        reason:
            'proof-layer behaviors with no deliberate-mutant row citing '
            'their killing test in verification.md §4: ${missing.join(', ')}',
      );
    });

    test('every cited killing test file exists', () {
      final missingFiles = <String>[
        for (final path in _proofLayerBehaviors.values)
          if (!File('$_repoRoot/zorphy/$path').existsSync()) path,
      ];
      expect(
        missingFiles,
        isEmpty,
        reason:
            'proof-layer rows citing a killing test that does not exist: '
            '${missingFiles.join(', ')}',
      );
    });
  });
}

/// True when [section4] has a table row (a `|`-line) naming both [behaviorId]
/// and [testPath] as COMPLETE cells. A cell is compared after trimming and
/// removing Markdown code/emphasis delimiters, so a citation that merely
/// contains the inventory path as a substring (e.g. a trailing typo that keeps
/// the path a prefix) does not satisfy the row.
bool _hasRow(String section4, String behaviorId, String testPath) {
  for (final line in section4.split('\n')) {
    if (!line.startsWith('|')) continue;
    final cells = line
        .split('|')
        .map((cell) => cell.trim().replaceAll(RegExp(r'[`*]'), ''))
        .toList();
    if (cells.contains(behaviorId) && cells.contains(testPath)) return true;
  }
  return false;
}
