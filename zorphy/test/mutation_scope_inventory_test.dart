/// The mutation-scope inventory gate (specs/440 all-file rollout).
///
/// The sweep started as a hand-listed scope and grew one row at a time, so
/// "the manifest has 49 entries" was never the same claim as "the tree is
/// covered": measured, 98 hand-written sources across the three packages carry
/// 5,118 mutants, of which the manifest names 49 files / 2,562 mutants. This
/// test makes the difference a failing test instead of a memory: **every
/// hand-written `lib/**/*.dart` source is in the manifest, matched by an
/// `mutation-exclusions.txt` row, or declared in `mutation-sweep-backlog.txt` with a
/// reason.**
///
/// Nothing is exempted by accident: the exclusion registry is
/// `mutation-exclusions.txt` beside the manifest (so the proof layer stays
/// declared in one place), and the registry is the only other way out. A new
/// source that lands in none of the three fails here, in the PR that adds it.
///
/// This file sits at `test/` and not under a suite directory on purpose:
/// `zmutation_gate ratchet` reads and rewrites `mutationUngradedBudget` at
/// `<root>/test/mutation_scope_inventory_test.dart`, a fixed location in the
/// published gate. Anywhere else, a clean batch sweeps, then crashes before
/// lowering the ceiling.
library;

import 'dart:io';

import 'package:test/test.dart';

/// The three packages whose `lib/` trees this repo owns.
const List<String> packages = <String>[
  'zorphy',
  'zorphy_annotation',
  'zorphy_migrator',
];

/// The most registry entries this repo may declare (AGENTS.md rule 7: the
/// backlog only shrinks).
///
/// The number is a *ceiling*, not a target: promoting a file into the manifest
/// lowers the real count, and this constant must be lowered in the same PR —
/// `zmutation_gate ratchet` does both when the sweep comes back clean. Raising
/// it is a reviewed decision, never a way to land a file.
const int mutationBacklogBudget = 0;

/// How many SCOPED files no sweep has graded yet — the queue this repo actually
/// has, and the one `mutationBacklogBudget` cannot measure.
///
/// The two are not the same question. A backlog row is a file somebody declared
/// out of the sweep; a scoped file missing from `mutation-swept.txt` is work
/// nobody has done. Reading `mutationBacklogBudget = 0` as "nothing outstanding"
/// is how 103 of 210 scoped files stayed ungraded while the suite was green —
/// the registry was simply empty.
///
/// It only goes down: `zmutation_gate ratchet --swept mutation-swept.txt
/// --budget-constant mutationUngradedBudget` appends a batch to the ledger and
/// rewrites this number in the same commit. Measured 2026-12-26 on the merged
/// tree: 227 scoped, 120 graded, 107 pending (`mutationBacklogBudget` sits at 0
/// beside it — the registry is empty, which says nothing about these 107). The
/// 105 -> 108 rise was the three #1344 decomposition parts (the two #1277
/// resolver parts were already counted in the base 105), 108 -> 110 the two
/// #1347 parts (`field_extraction.dart`, `variant_extraction.dart`), and this
/// PR's ratchet sweep grades three more (`signal_forwarding.dart`,
/// `wire_codec_table_emitter.dart`, `wire_codec_table.dart`), 110 -> 107.
/// The 107 -> 109 rise is the two new sources #1493 and #1494 landed without
/// manifest rows — `codemod_codecs_support.dart` and
/// `zorphy_migrator/lib/src/version.dart` — added to the manifests by the
/// base-green repair (measured 2026-12-29: 233 scoped, 124 graded, 109
/// pending). The 109 -> 110 rise is the `resolver_checks.dart` decomposition
/// part the base-green repair added to keep `hierarchy_resolver.dart` under
/// the 350-LOC ceiling (measured 2026-12-29: 234 scoped, 124 graded, 110
/// pending). The 110 -> 124 rise is the base-green repair's scope catch-up: 11
/// hand-written sources recent merges landed without manifest rows — eight in
/// `zorphy` (the two re-applied #1463 split parts
/// `entity_template_spec_a.dart`/`entity_template_spec_b.dart`,
/// `mutating_commands.dart`, `version_checker_internal.dart`,
/// `sample_value_ast_builder_internal.dart`, `entity_fields_generator_internal.dart`,
/// `json_pointer_emitter_internal.dart`, `builder_core_support.dart`) and three
/// in `zorphy_migrator` (`cli/migrator_cli_internal.dart`,
/// `exchangeable_detector_internal.dart`, `mapping_internal.dart`) — added to
/// the manifests by the repair (measured 2026-12-29: 248 scoped, 124 graded,
/// 124 pending; the merged tree before these 11 was 237 scoped and 113
/// pending). The 124 -> 126 rise is the same base-green repair's next pass:
/// two more `#1457` sources merged through `#1492` without manifest rows
/// (`zorphy/lib/src/json_to_entity/engine.dart`,
/// `zorphy/lib/src/json_to_entity/from_json_pipeline.dart`) and one new part
/// the repair split out of `entity_config.dart`
/// (`zorphy/lib/src/cli/models/entity_config/field_definition.dart`) — 250
/// scoped, 124 graded, 126 pending. The 126 -> 128 rise is the #1528
/// `builder_core.dart` split: the manifest
/// replaced the graded `shared_part_builder/builder_core.dart` row with two
/// parts (`builder_core_graph.dart`, `builder_core_build.dart`) and the swept
/// ledger withdrew the old row — 253 scoped, 125 graded, 128 pending (the two
/// parts measured 43 + 45 mutants by the census). The ratchet lowers it again
/// once they are swept.
///
/// This batch — `build_commands.dart` + `entity_commands.dart` graded clean by
/// the mutation ratchet (0 survivors each) — lowers it 128 -> 126 in the same
/// commit. `mutating_commands.dart` was swept in the same batch with 5 survivors
/// and is deliberately neither promoted nor added to the backlog (AGENTS.md
/// rule 8: a survivor is an assertion/source-shape finding, not a backlog row).
// 132 on the merged tree: the #1581 split relocates graded monolith content
// into four NEW part files (entity_generation, mapping_factories,
// validator_principal_key, json_pointer_resolution) that no sweep has graded
// yet, on top of the 127 the union ledger carried. The monoliths themselves
// shrank by the same content, so total mutants are unchanged; the ratchet
// grades the four parts and walks 132 back down. Raised from 127 with this
// written reason per AGENTS.md rule 7 (PR #1647).
//
// 132 -> 128 on the #1712 merge resolution (2027-01-01): the ledger gains the
// three original ratchet rows the push twin never recorded
// (`entity_fields_generator_internal.dart`, `intent_emitter/decode.dart`,
// `mcp/zorphy_mcp_server/tools.dart`); all three sources are byte-identical to
// their clean-sweep commit d0f05219. A forced-zero census on the merged tree
// measured 128 ungraded with those rows (131 without them — the 132 ceiling
// carried one unit of slack after #1731 promoted `archetype_composer.dart`).
// Set to the measured value per AGENTS.md rule 7. The equality-partition
// bookkeeping that had accumulated on the #1712 branch was dropped in favour
// of the reviewed standalone partition #1723, so it contributes no rows here.
//
// 128 -> 131 on the #1723 equality partition merge (2027-01-01): the facade
// plus three new parts (`equality/{collections,core,hash}.dart`) are
// registered in both manifests but are deliberately NOT in
// `mutation-swept.txt` — each still carries surviving mutants (18/20/5
// focused, 6/20/5 broad per the #1718 cycle-log), and a swept row claims zero
// survivors. A forced-zero census on the merged tree measured 131 ungraded
// (128 + the three new parts). Raised with this written reason per AGENTS.md
// rule 7 and the #1581/#1647 split precedent; the ratchet walks it back down
// as the three parts are swept clean.
//
// 131 -> 132 on the #1730 grouped-parts merge (2027-01-01): the split out of
// `shared_part_builder/builder_core_build.dart` adds one new scoped source
// (`shared_part_builder/grouped_parts.dart`, 35 measured mutants recorded in
// mutation-weights.txt) that no sweep has graded yet. A census on the merged
// tree measured 132 ungraded (131 + the new part). Raised with this written
// reason per AGENTS.md rule 7 and the #1581/#1647 split precedent, by the
// base-green repair for the #1730 merge; the ratchet walks it back down once
// the part is swept.
//
// 132 -> 129 on the #1743 ratchet merge resolution (2027-01-01): the ratchet
// batch appended three swept rows the master ledger did not carry
// (`contract_test_ast_emitter/union_group.dart`,
// `emission/polymorphic_patch_emitter/member_stage_apply.dart`,
// `migration/v3_codemod/codemod_ast.dart`). A census on the merged tree
// measured 129 ungraded (132 - 3). Lowered with this written reason per
// AGENTS.md rule 7; the ratchet walks it back down as it grades more.
//
// #1778 (2027-01-02): corrected to the measured ungraded count, 120. The
// mutation-ratchet batch appended three swept rows, but the PR had lowered
// this constant by 8 (to 115) instead of by the 3 rows actually graded,
// leaving the budget below the measured count and turning the inventory gate
// red ("the ungraded queue only shrinks").
const int mutationUngradedBudget = 120;

/// Generated output: emitted in place by a builder, never hand-written.
final RegExp generatedPart = RegExp(r'\.(g|zfa|zorphy)\.dart$');

/// The scope manifest, relative to the package this test runs in.
const String manifestPath = 'mutation-scope.xml';

/// The record of which scoped files have been graded with zero survivors.
///
/// The complement of the scope inside this ledger is the real backlog, and the
/// shared gate's ratchet is what drains it (`--swept`).
const String sweptLedgerPath = 'mutation-swept.txt';

/// The migrator's own manifest, relative to the repo root.
///
/// `zorphy`'s manifest reaches into `zorphy_annotation` with `../` entries (its
/// test command reads that runtime), but it never reaches the migrator, which
/// has its own suite and therefore its own scope.
const String migratorManifestPath = '../zorphy_migrator/mutation-scope.xml';

/// The declared-unswept registry, beside the manifest.
const String registryPath = 'mutation-sweep-backlog.txt';

/// The measured record of every declared exclusion
/// (`zmutation_gate exclusions --probe` writes it). An exclusion with no row
/// here is a claim, not a measurement.
const String exclusionProbesPath = 'mutation-exclusion-probes.txt';

/// How many declared exclusions may still be unprobed. It only goes down: the
/// registry row leaves when a probe promotes the file.
const int mutationUnprobedBudget = 0;

/// The declared exclusions, beside the manifest: `<path><TAB><reason>`, with
/// paths relative to the package this manifest sits in.
///
/// It is a file, not a shell array in `scripts/mutation_gate.sh`, because the
/// shared gate owns the queue now: `zmutation_gate exclusions --probe <path>`
/// writes the verdict and promotes a clean file into the manifest, and
/// `--strict` fails on a row with no probe behind it.
const String exclusionRegistryPath = 'mutation-exclusions.txt';

/// The `<file>` entries a `mutation_test` manifest declares (package-relative).
Set<String> scopedTargets(String manifestXml) =>
    RegExp('<file>([^<]+)</file>')
        .allMatches(manifestXml)
        .map((m) => m.group(1)!.trim())
        .toSet();

/// A probe ledger row: `path`, `verdict`, `mutants`, `survivors`, `seconds`.
final class ExclusionProbeRow {
  const ExclusionProbeRow({
    required this.path,
    required this.verdict,
    required this.mutants,
    required this.survivors,
    required this.seconds,
  });

  final String path;
  final String verdict;
  final int mutants;
  final int survivors;
  final int seconds;
}

/// Every probe the ledger records, keyed by repo-relative path.
///
/// The wire form is the shared gate's, so a row this test cannot read is a row
/// `zmutation_gate exclusions` cannot read either — which is why [malformed]
/// comes back instead of a silently shorter map.
(Map<String, ExclusionProbeRow>, List<String>) probeRows(String source) {
  final rows = <String, ExclusionProbeRow>{};
  final malformed = <String>[];
  for (final line in source.split('\n')) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final cells = line.split('\t').map((String cell) => cell.trim()).toList();
    if (cells.length != 5) {
      malformed.add('$line — expected 5 tab-separated cells');
      continue;
    }
    final mutants = int.tryParse(cells[2]);
    final survivors = int.tryParse(cells[3]);
    final seconds = int.tryParse(cells[4]);
    if (mutants == null || survivors == null || seconds == null) {
      malformed.add('$line — unreadable counts');
      continue;
    }
    rows[normalizeRepoPath('zorphy', cells[0])] = ExclusionProbeRow(
      path: normalizeRepoPath('zorphy', cells[0]),
      verdict: cells[1],
      mutants: mutants,
      survivors: survivors,
      seconds: seconds,
    );
  }
  return (rows, malformed);
}

/// A manifest entry resolved against the package that owns the manifest, as a
/// repo-relative path: `zorphy` + `../zorphy_annotation/lib/a.dart` ->
/// `zorphy_annotation/lib/a.dart`.
String normalizeRepoPath(String package, String entry) {
  final parts = <String>[];
  for (final segment in '$package/$entry'.split('/')) {
    if (segment == '.' || segment.isEmpty) continue;
    if (segment == '..') {
      if (parts.isNotEmpty) parts.removeLast();
      continue;
    }
    parts.add(segment);
  }
  return parts.join('/');
}

/// `minimatch`-style glob match, supporting `**` across separators.
bool matchesGlob(String path, String glob) {
  final pattern = StringBuffer('^');
  var i = 0;
  final normalized = glob.replaceAll(r'\', '/');
  while (i < normalized.length) {
    if (normalized.startsWith('**/', i)) {
      pattern.write('(?:.+/)?');
      i += 3;
    } else if (normalized.startsWith('**', i)) {
      pattern.write('.*');
      i += 2;
    } else if (normalized[i] == '*') {
      pattern.write('[^/]*');
      i += 1;
    } else if (normalized[i] == '?') {
      pattern.write('[^/]');
      i += 1;
    } else {
      pattern.write(RegExp.escape(normalized[i]));
      i += 1;
    }
  }
  pattern.write(r'$');
  return RegExp(pattern.toString()).hasMatch(path);
}

/// `path<TAB>reason` declarations from the registry, comments skipped.
Map<String, String> registryDeclarations(String source) {
  final declared = <String, String>{};
  for (final raw in source.split('\n')) {
    final line = raw.trimRight();
    if (line.isEmpty || line.trimLeft().startsWith('#')) continue;
    final tab = line.indexOf('\t');
    if (tab < 0) {
      declared[line.trim()] = '';
    } else {
      declared[line.substring(0, tab).trim()] = line.substring(tab + 1).trim();
    }
  }
  return declared;
}

/// Every `.dart` file under [root], normalized and sorted.
List<String> dartFilesUnder(String root) {
  final directory = Directory(root);
  if (!directory.existsSync()) return const <String>[];
  return directory
      .listSync(recursive: true)
      .whereType<File>()
      .map((File file) => file.path.replaceAll(r'\', '/'))
      .where((String path) => path.endsWith('.dart'))
      .toList(growable: false)
    ..sort();
}

void main() {
  final handWritten = <String>[];
  for (final package in packages) {
    for (final path in dartFilesUnder('../$package/lib')) {
      if (generatedPart.hasMatch(path)) continue;
      handWritten.add(path.replaceFirst('../', ''));
    }
  }

  final manifest = File(manifestPath).readAsStringSync();
  final scoped = <String>{
    // A `../` entry is relative to the package this manifest sits in, so it is
    // resolved the way the sweep resolves it: against `zorphy/`.
    for (final entry in scopedTargets(manifest))
      normalizeRepoPath('zorphy', entry),
  };
  if (File(migratorManifestPath).existsSync()) {
    for (final entry in scopedTargets(
      File(migratorManifestPath).readAsStringSync(),
    )) {
      scoped.add(normalizeRepoPath('zorphy_migrator', entry));
    }
  }
  final registry = registryDeclarations(File(registryPath).readAsStringSync());
  final exclusionRows = registryDeclarations(
    File(exclusionRegistryPath).readAsStringSync(),
  );
  final excludes = <String>[
    for (final path in exclusionRows.keys) normalizeRepoPath('zorphy', path),
  ];

  group('mutation scope inventory (specs/440 all-file rollout)', () {
    test(
      'every hand-written source is swept, adapter-excluded, or declared',
      () {
        expect(handWritten, isNotEmpty);

        final covered = <String>{...scoped, ...registry.keys};
        final unaccounted = handWritten
            .where((String path) => !covered.contains(path))
            .where(
              (String path) =>
                  !excludes.any((String glob) => matchesGlob(path, glob)),
            )
            .toList(growable: false);

        expect(
          unaccounted,
          isEmpty,
          reason:
              'A hand-written lib/**/*.dart source must be added to '
              '$_pkgScopeNote in the PR that adds it, or declared in '
              '$registryPath with the measured reason it is out of the sweep. '
              'Anything else is never graded:\n${unaccounted.join('\n')}',
        );
      },
    );

    test(
      'the registry is the only record of unswept sources, and it is reasoned',
      () {
        final unreasoned = registry.entries
            .where((MapEntry<String, String> entry) => entry.value.isEmpty)
            .map((MapEntry<String, String> entry) => entry.key)
            .toList(growable: false);

        expect(
          unreasoned,
          isEmpty,
          reason:
              'An exemption without a reason is indistinguishable from a file '
              'nobody remembered to list. State why it is out of the sweep and '
              'the mutant count behind it:\n${unreasoned.join('\n')}',
        );
      },
    );

    // WORKAROUND(pr-1641-mutation-coverage-misfire): https://github.com/arrrrny/zorphy/issues/1683 — .workarounds/pr-1641-mutation-coverage-misfire/workaround.md
    test('the ungraded queue only shrinks', () {
      // A scope promotion changes the manifest, not a source: a push run
      // cancelled by the next merge leaves a file the manifest claims is
      // covered and no sweep has ever touched. That gap is this number, and it
      // is the one `mutationBacklogBudget` cannot express.
      final ledger = <String>{
        for (final line in File(sweptLedgerPath).readAsLinesSync())
          if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#'))
            line.split('\t').first.trim(),
      };
      final ungraded = <String>[
        for (final path in scoped)
          if (!ledger.contains(path)) path,
      ]..sort();

      expect(
        ledger.difference(scoped),
        isEmpty,
        reason: 'a $sweptLedgerPath row must name a scoped file',
      );

      expect(
        ungraded.length,
        lessThanOrEqualTo(mutationUngradedBudget),
        reason:
            'AGENTS.md rule 6: a scoped file no sweep graded is a coverage '
            'claim nobody measured. ${ungraded.length} scoped files have no '
            '$sweptLedgerPath row and the ceiling is '
            '$mutationUngradedBudget. Grade a batch with '
            '`zmutation_gate ratchet --swept $sweptLedgerPath '
            '--budget-constant mutationUngradedBudget`, or lower the scope. '
            'The first few:\n${ungraded.take(10).join('\n')}',
      );
    });

    test('the backlog only shrinks', () {
      expect(
        registry.length,
        lessThanOrEqualTo(mutationBacklogBudget),
        reason:
            'AGENTS.md rule 7: $registryPath is a to-do list, so an entry that '
            'was not there yesterday means a file got further from coverage. '
            'Promote a file into the manifest instead, or lower the budget in '
            'this test and say why in the PR. '
            '${registry.length} entries declared, budget '
            '$mutationBacklogBudget.',
      );
    });

    test('no manifest or registry entry is a ghost', () {
      final missing = <String>[
        for (final path in scoped)
          if (!File('../$path').existsSync()) path,
        for (final path in registry.keys)
          if (!File('../$path').existsSync()) path,
      ];

      expect(
        missing,
        isEmpty,
        reason:
            'A declaration that names nothing makes the gate pass over '
            'nothing. Delete the entry; a renamed file needs its new path, not '
            'a stale one:\n${missing.join('\n')}',
      );
    });

    test('a swept file is never also declared as backlog', () {
      final both = scoped
          .intersection(registry.keys.toSet())
          .toList(growable: false);

      expect(
        both,
        isEmpty,
        reason:
            'The registry is the unswept half, so a file in both places makes '
            'the two records disagree:\n${both.join('\n')}',
      );
    });

    test('no generated output is swept or declared', () {
      final leaked = <String>[
        ...scoped.where(generatedPart.hasMatch),
        ...registry.keys.where(generatedPart.hasMatch),
      ];

      expect(
        leaked,
        isEmpty,
        reason:
            'Generated `*.zorphy.dart` / `*.g.dart` / `*.zfa.dart` output is '
            'emitted boilerplate: mutating it grades the generator. Cover it '
            'with its emitted contract suite instead:\n${leaked.join('\n')}',
      );
    });

    test('the manifest pins the schema version and a test command', () {
      expect(
        RegExp('<mutations version="([^"]+)">').firstMatch(manifest)?.group(1),
        '1.2',
        reason:
            '$_pkgScopeNote must pin `<mutations version="1.2">`: it is the '
            'schema mutation_test reads.',
      );
      expect(
        RegExp('<command group="test"').hasMatch(manifest),
        isTrue,
        reason: '$_pkgScopeNote declares no `<command group="test">`.',
      );
    });

    test('every emission source is either swept or declared, never neither', () {
      // The emission layer is where a new emitter lands, and an unaccounted file
      // is a file no gate grades: neither swept (it would be in the manifest) nor
      // declared here. This is the accounting that a glob cannot give — a glob
      // hides the files it covers, and `lib/src/generation/**` matched nothing at
      // all while the suite still asserted it was declared.
      // The test runs with the package root as its cwd, so the emission tree is
      // `lib/src/emission` here and `zorphy/lib/src/emission` in the adapter.
      final emissionDir = Directory('lib/src/emission');
      final emissionSources = emissionDir.existsSync()
          ? emissionDir
                .listSync()
                .whereType<File>()
                .map((File f) => 'zorphy/${f.path.replaceAll(r'\', '/')}')
                .where(
                  (String path) =>
                      path.endsWith('.dart') &&
                      !path.endsWith('.g.dart') &&
                      !path.endsWith('.zorphy.dart'),
                )
                .toList(growable: false)
          : const <String>[];

      expect(emissionSources, isNotEmpty);

      final excluded = excludes.toSet();
      final unaccounted = emissionSources
          .where(
            (String path) => !scoped.contains(path) && !excluded.contains(path),
          )
          .toList(growable: false);

      expect(
        unaccounted,
        isEmpty,
        reason:
            'An emission source is in neither `zorphy/mutation-scope.xml` nor '
            '$exclusionRegistryPath. Probe it with '
            '`zmutation_gate exclusions --probe <path>`: a file that sweeps gets '
            'promoted into the manifest, a file that spawns a compiler keeps a '
            'registry row with that reason.\n${unaccounted.join('\n')}',
      );
    });

    test('every declared exclusion carries a measurement', () {
      final registryProblems = exclusionRows.entries
          .where((MapEntry<String, String> entry) => entry.value.isEmpty)
          .map((MapEntry<String, String> entry) => entry.key)
          .toList(growable: false);
      expect(
        registryProblems,
        isEmpty,
        reason:
            'A registry row without a reason is indistinguishable from a file '
            'nobody remembered to exclude. Say which emitter cannot run inside '
            'a sweep, and the measurement behind it:\n'
            '${registryProblems.join('\n')}',
      );

      final (rows, malformed) = probeRows(
        File(exclusionProbesPath).readAsStringSync(),
      );
      expect(
        malformed,
        isEmpty,
        reason:
            'The ledger must speak the shared gate\'s wire form '
            '(`<path><TAB><verdict><TAB><mutants><TAB><survivors><TAB><seconds>`), '
            'because `zmutation_gate exclusions` is what writes it:\n'
            '${malformed.join('\n')}',
      );

      final unmeasured = excludes
          .where((String path) => !rows.containsKey(path))
          .toList(growable: false);
      expect(
        unmeasured,
        isEmpty,
        reason:
            '$exclusionRegistryPath declares a file with no probe line, so the '
            'suite is asserting coverage of something nobody measured:\n'
            '${unmeasured.join('\n')}',
      );

      expect(
        unmeasured.length,
        lessThanOrEqualTo(mutationUnprobedBudget),
        reason:
            '${unmeasured.length} exclusions are still unprobed, above the '
            'budget of $mutationUnprobedBudget. Probe one with '
            '`dart run zuraffa_mutation_gate:zmutation_gate exclusions --probe '
            '<path>`, then lower the budget:'
            '\n${unmeasured.join('\n')}',
      );

      // AC4 of #1441: a `no-report` probe verdict is INCONCLUSIVE, not a settled
      // measurement — it means the sweep produced no report, so an exclusion
      // resting on one is unproven and must not be accepted. Re-probe it to a
      // real verdict (promotable/excluded with counts) or remove it from the
      // registry:
      // `dart run zuraffa_mutation_gate:zmutation_gate exclusions --probe <path>`.
      final noReportSettle = excludes
          .where((String path) => rows[path]?.verdict == 'no-report')
          .toList(growable: false);
      expect(
        noReportSettle,
        isEmpty,
        reason:
            'A declared exclusion resting on an inconclusive `no-report` probe '
            'is not a measurement. Re-probe it to a real verdict or remove it '
            'from $exclusionRegistryPath:\n'
            '${noReportSettle.join('\n')}',
      );
    });

    test('the probe record has no stale bookkeeping', () {
      final (rows, _) = probeRows(File(exclusionProbesPath).readAsStringSync());
      final known = <String>{'promotable', 'excluded', 'timeout', 'no-report'};
      final problems = <String>[];
      for (final row in rows.values) {
        if (!known.contains(row.verdict)) {
          problems.add('${row.path} -> unknown verdict "${row.verdict}"');
        }
        // A promoted file left the registry when it joined the manifest, so its
        // row says `promotable`. Any other verdict for a path nobody excludes is
        // bookkeeping for a decision that no longer exists.
        if (!excludes.contains(row.path) && row.verdict != 'promotable') {
          problems.add(
            '${row.path} -> "${row.verdict}" but it is not in '
            '$exclusionRegistryPath',
          );
        }
      }
      expect(problems, isEmpty, reason: problems.join('\n'));
    });

    test('no exclusion outlives the file it excludes', () {
      final missing = excludes
          .where((String path) => !File(_packageRelative(path)).existsSync())
          .toList(growable: false);

      expect(
        missing,
        isEmpty,
        reason:
            '$exclusionRegistryPath names a file that is not on disk, so the '
            'declaration is asserting coverage of nothing (this is how a dead '
            '`lib/src/generation/**` glob survived):\n${missing.join('\n')}',
      );
    });
  });
}

/// An `EXCLUDES` entry (repo-relative, `zorphy/lib/...`) as a path this test
/// can stat from the package root it runs in.
String _packageRelative(String repoRelative) =>
    repoRelative.startsWith('zorphy/')
    ? repoRelative.substring('zorphy/'.length)
    : repoRelative;

/// The manifest's location, quoted in failure messages.
const String _pkgScopeNote = 'zorphy/mutation-scope.xml';
