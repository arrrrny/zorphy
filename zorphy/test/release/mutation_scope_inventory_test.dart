/// The mutation-scope inventory gate (specs/440 all-file rollout).
///
/// The sweep started as a hand-listed scope and grew one row at a time, so
/// "the manifest has 49 entries" was never the same claim as "the tree is
/// covered": measured, 98 hand-written sources across the three packages carry
/// 5,118 mutants, of which the manifest names 49 files / 2,562 mutants. This
/// test makes the difference a failing test instead of a memory: **every
/// hand-written `lib/**/*.dart` source is in the manifest, matched by an
/// adapter `EXCLUDES` glob, or declared in `mutation-sweep-backlog.txt` with a
/// reason.**
///
/// Nothing is exempted by accident: the adapter's `EXCLUDES` is read from
/// `scripts/mutation_gate.sh` (so the proof layer stays declared in one place),
/// and the registry is the only other way out. A new source that lands in none
/// of the three fails here, in the PR that adds it.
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
/// `dart run tool/mutation_ratchet.dart --apply` does both when the sweep comes
/// back clean. Raising it is a reviewed decision, never a way to land a file.
const int mutationBacklogBudget = 21;

/// Generated output: emitted in place by a builder, never hand-written.
final RegExp generatedPart = RegExp(r'\.(g|zfa|zorphy)\.dart$');

/// The scope manifest, relative to the package this test runs in.
const String manifestPath = 'mutation-scope.xml';

/// The migrator's own manifest, relative to the repo root.
///
/// `zorphy`'s manifest reaches into `zorphy_annotation` with `../` entries (its
/// test command reads that runtime), but it never reaches the migrator, which
/// has its own suite and therefore its own scope.
const String migratorManifestPath = '../zorphy_migrator/mutation-scope.xml';

/// The declared-unswept registry, beside the manifest.
const String registryPath = 'mutation-sweep-backlog.txt';

/// The measured record of every file the adapter excludes
/// (`scripts/probe_exclusion.sh` writes it). An exclusion with no line here is a
/// claim, not a measurement.
const String exclusionProbesPath = 'mutation-exclusion-probes.txt';

/// How many declared exclusions may still be unprobed. It only goes down: the
/// script rewrites it after each probe.
const int mutationUnprobedBudget = 9;

/// The adapter that owns the `EXCLUDES` globs.
const String adapterPath = '../scripts/mutation_gate.sh';

/// The `<file>` entries a `mutation_test` manifest declares (package-relative).
Set<String> scopedTargets(String manifestXml) =>
    RegExp('<file>([^<]+)</file>')
        .allMatches(manifestXml)
        .map((m) => m.group(1)!.trim())
        .toSet();

/// The `EXCLUDES=( ... )` globs an adapter declares, as repo-relative globs.
List<String> adapterExcludes(String scriptSource) {
  final match = RegExp(
    r'EXCLUDES=\((.*?)\n\)',
    dotAll: true,
  ).firstMatch(scriptSource);
  if (match == null) return const <String>[];
  return RegExp("'([^']+)'")
      .allMatches(match.group(1)!)
      .map((m) => m.group(1)!.trim())
      .toList();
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
  final excludes = adapterExcludes(File(adapterPath).readAsStringSync());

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
            'An emission source is in neither `zorphy/mutation-scope.xml` nor the '
            'adapter\'s EXCLUDES. Probe it with a one-file manifest: a file that '
            'sweeps gets swept, a file that spawns a compiler gets declared with '
            'that reason.\n${unaccounted.join('\n')}',
      );
    });

    test('every declared exclusion carries a measurement', () {
      final probes = File(exclusionProbesPath);
      expect(
        probes.existsSync(),
        isTrue,
        reason:
            'Expected $exclusionProbesPath — run `scripts/probe_exclusion.sh '
            '<path>` to create it. An exclusion nobody measured is the state '
            '`lib/src/generation/**` was in when it matched no file at all.',
      );

      final rows = <String, String>{};
      for (final line in probes.readAsLinesSync()) {
        if (line.trim().isEmpty || line.startsWith('#')) continue;
        final parts = line.split('\t');
        if (parts.length < 2) continue;
        rows[parts[0]] = parts[1];
      }

      final unmeasured = excludes
          .where((String path) => !rows.containsKey(path))
          .toList(growable: false);
      expect(
        unmeasured,
        isEmpty,
        reason:
            'EXCLUDES declares a file with no probe line, so the suite is '
            'asserting coverage of something nobody measured:\n'
            '${unmeasured.join('\n')}',
      );

      final unprobed = rows.entries
          .where((MapEntry<String, String> row) => row.value == 'unprobed')
          .map((MapEntry<String, String> row) => row.key)
          .toList(growable: false);
      expect(
        unprobed.length,
        lessThanOrEqualTo(mutationUnprobedBudget),
        reason:
            '${unprobed.length} exclusions are still unprobed, above the '
            'budget of $mutationUnprobedBudget. Probe one with '
            '`scripts/probe_exclusion.sh`, then lower the budget:\n'
            '${unprobed.join('\n')}',
      );
    });

    test('the probe record has no stale bookkeeping', () {
      final probes = File(exclusionProbesPath);
      if (!probes.existsSync()) return;
      final known = {
        'unprobed',
        'promotable',
        'excluded',
        'timeout',
        'no-report',
      };
      final problems = <String>[];
      for (final line in probes.readAsLinesSync()) {
        if (line.trim().isEmpty || line.startsWith('#')) continue;
        final parts = line.split('\t');
        if (parts.length < 2) {
          problems.add('malformed line: $line');
          continue;
        }
        final path = parts[0];
        final status = parts[1];
        if (!known.contains(status)) {
          problems.add('$path -> unknown status "$status"');
        }
        // A promoted file leaves EXCLUDES, so its line must say so. Any other
        // status for a path nobody excludes is bookkeeping for a decision that
        // no longer exists.
        if (!excludes.contains(path) && status != 'promotable') {
          problems.add('$path -> "$status" but it is not in EXCLUDES');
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
            'EXCLUDES names a file that is not on disk, so the declaration is '
            'asserting coverage of nothing (this is how a dead '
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
