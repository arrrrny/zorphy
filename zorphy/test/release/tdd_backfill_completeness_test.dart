import 'dart:io';

import 'package:test/test.dart';

/// TDD backfill completeness gate (issue #392, scope B).
///
/// The v3 line landed ~16 lib-only features test-after (no RED cycle-log
/// record). The backfill is honest paperwork: every `specs/*/` carries a
/// `tdd/test-list.md`, the lib-only feature set has one row each (DONE only
/// when a named test file asserts the behavior), and
/// `specs/142-v3-0-0-refactor/tdd/verification.md` has one row per FR and per
/// NFR declared in its `spec.md`. This test makes the paperwork mechanical:
/// a missing artifact fails CI instead of silently drifting.
///
/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

Directory get _specsRoot => Directory('$_repoRoot/specs');

/// Reads [relative] under the repo root; fails the test when missing.
String _read(String relative) {
  final file = File('$_repoRoot/$relative');
  expect(
    file.existsSync(),
    isTrue,
    reason: 'required TDD artifact missing: $relative',
  );
  return file.readAsStringSync();
}

/// Every `specs/<NNN>-<slug>/` directory id.
List<String> get _specDirs => _specsRoot
    .listSync()
    .whereType<Directory>()
    .map((d) => d.path.split('/').last)
    .toList();

/// The lib-only feature set from issue #392 scope B — the commits whose lib
/// change landed without a RED cycle-log record. Each row is DONE only when
/// the named test file exists and actually mentions the behavior's surface.
const _libOnlyFeatures = <String, String>{
  '#176': 'test/release/archetype_zero_toggle_gate_test.dart',
  '#181': 'test/runtime/patch_algebra_property_test.dart',
  '#187': 'test/emission/generic_boundary_codec_test.dart',
  '#215': 'test/generation/enum_wire_boundary_test.dart',
  '#301': 'test/golden/archetype_composer_golden_test.dart',
  '#303': 'test/runtime/nested_and_collection_patch_test.dart',
  '#309': 'test/parser/shared_part_builder_cache_test.dart',
  '#310': 'test/emission/json_alias_golden_test.dart',
  '#313': 'test/generation/enum_collection_wire_test.dart',
  '#317': 'test/generation/enum_wire_boundary_test.dart',
  '#319': 'test/release/wire_capability_matrix_test.dart',
  '#337': 'test/audit/class_name_convention_test.dart',
  // #347 (the smart-merge public export) was retired in #1027 together with
  // the merge module; there is no test file left to name.
  '#351': 'test/release/sdk_floor_alignment_test.dart',
  '#358': 'test/release/lib_src_tree_diff_guard_test.dart',
  '#368': 'test/audit/source_emitter_stringbuffer_audit_test.dart',
};

void main() {
  group('TDD backfill completeness (issue #392, scope B)', () {
    test('every specs/*/ carries a tdd/test-list.md', () {
      final dirs = _specDirs;
      expect(dirs, isNotEmpty, reason: 'no specs/ directories found');
      final missing = <String>[
        for (final dir in dirs)
          if (!File('$_repoRoot/specs/$dir/tdd/test-list.md').existsSync()) dir,
      ];
      expect(
        missing,
        isEmpty,
        reason:
            'specs/*/ without tdd/test-list.md: ${missing.join(', ')} — every '
            'feature spec needs a backfilled test list',
      );
    });

    test(
      'every lib-only feature has a DONE/TODO row with a real test file',
      () {
        final testList = _read('specs/142-v3-0-0-refactor/tdd/test-list.md');
        final missingRows = <String>[
          for (final issue in _libOnlyFeatures.keys)
            if (!testList.contains(issue)) issue,
        ];
        expect(
          missingRows,
          isEmpty,
          reason:
              'lib-only features with no row in 142 test-list.md: '
              '${missingRows.join(', ')}',
        );

        final missingFiles = <String>[
          for (final entry in _libOnlyFeatures.entries)
            if (!File('$_repoRoot/zorphy/${entry.value}').existsSync())
              '${entry.key} -> ${entry.value}',
        ];
        expect(
          missingFiles,
          isEmpty,
          reason:
              'lib-only feature rows naming a test file that does not exist: '
              '${missingFiles.join(', ')}',
        );

        // A row is DONE only when its named test file exists — assert one table
        // row line carries the issue id, the DONE state, and the test file.
        final rows = testList.split('\n').where((l) => l.startsWith('|'));
        for (final entry in _libOnlyFeatures.entries) {
          final hit = rows.any(
            (row) =>
                row.contains(entry.key) &&
                row.contains('DONE') &&
                row.contains(entry.value),
          );
          expect(
            hit,
            isTrue,
            reason:
                '${entry.key} needs one table row containing DONE and its test '
                'file (${entry.value})',
          );
        }
      },
    );

    test('verification.md has one row per FR and per NFR of spec.md', () {
      final spec = _read('specs/142-v3-0-0-refactor/spec.md');
      final verification = _read(
        'specs/142-v3-0-0-refactor/tdd/verification.md',
      );

      final requirementIds = <String>{
        ...RegExp(r'\*\*(FR-\d+)\*\*').allMatches(spec).map((m) => m[1]!),
        ...RegExp(r'\*\*(NFR-\d+)\*\*').allMatches(spec).map((m) => m[1]!),
      };
      expect(
        requirementIds,
        isNotEmpty,
        reason: 'spec.md declares no FR/NFR requirements to trace',
      );

      // Parse the requirement cell of each table row (the first `|`-delimited
      // cell) and collect the exact requirement IDs it names. A bare substring
      // search would let the NFR-1 row satisfy FR-1 (and vice versa), or a
      // passing mention in prose satisfy a missing row — so match the complete
      // ID as a whole token anchored at the start of a requirement cell. The
      // cell may wrap the ID in `**` (spec style) or leave it plain
      // (`| FR-1: …`, verification style).
      final rowIds = <String>{
        for (final line in verification.split('\n'))
          for (final m in RegExp(
            r'^\|\s*\**\s*(FR-\d+|NFR-\d+)\b',
          ).allMatches(line))
            m[1]!,
      };

      final uncovered = <String>[
        for (final id in requirementIds)
          if (!rowIds.contains(id)) id,
      ];
      expect(
        uncovered,
        isEmpty,
        reason:
            'verification.md has no row for: ${uncovered.join(', ')} — one row '
            'per FR and per NFR is required',
      );
    });

    test('the PR, push and non-cancelling workflows each run this gate', () {
      const command =
          'dart test -j 2 test/release/tdd_backfill_completeness_test.dart';
      for (final workflow in ['ci.yaml', 'dart.yml', 'version-sync.yaml']) {
        expect(
          _read('.github/workflows/$workflow'),
          contains(command),
          reason:
              '$workflow must run the TDD backfill completeness gate so a '
              'missing specs/*/tdd/test-list.md cannot merge unnoticed '
              '(PR #1627 turned master red after a cancelled CI run)',
        );
      }
    });

    test('the mutation scope guard pins spawn==0 as a deterministic gate', () {
      final guard = _read('zorphy/test/release/mutation_scope_guard_test.dart');
      expect(
        guard,
        contains('equals(0)'),
        reason: 'spawn-file count must be a hard equality to 0, not a ratchet',
      );
      expect(
        guard,
        isNot(contains('lessThan(90 * 1000)')),
        reason:
            'the release gate must not fail on elapsed wall time (Hard Rule 4: '
            'deterministic CI assertions only) — elapsed time is reported, '
            'never gated',
      );
    });
  });
}
