import 'dart:io';

import 'package:test/test.dart';

/// Does this diff change WHAT the mutation sweep judges? (issue #423)
///
/// `scripts/mutation_scope_delta.sh` answers that once for both CI jobs. It used
/// to be answered twice inline — the aggregate job matched source trees, the
/// scope manifest, the backlog registry and the probe record; each shard job
/// matched source trees and the scope manifest only. Two regexes over one diff,
/// free to disagree, and the shard one could not see a backlog change at all.
///
/// The case that motivated extracting it: a manifest edit that only reorders
/// entries or touches comments changes no mutant, yet the filename match
/// scheduled sixteen shard sweeps (arrrrny/zorphy#817 — ~24 shard-hours to
/// re-prove 2,564 mutants both sides judge identically).

/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _run(Directory root, List<String> command) {
  final result = Process.runSync(
    command.first,
    command.sublist(1),
    workingDirectory: root.path,
  );
  if (result.exitCode != 0) {
    fail(
      'command failed (${result.exitCode}): ${command.join(' ')}\n'
      '${result.stdout}\n${result.stderr}',
    );
  }
  return (result.stdout as String).trim();
}

void _git(Directory root, List<String> args) => _run(root, ['git', ...args]);

void _write(Directory root, String relative, String content) {
  File('${root.path}/$relative')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}

/// A two-file manifest in the shape the real ones take: comments and grouped
/// entries, so a formatting-only edit is representable.
String _manifest({
  List<String> files = const [],
  String command = 'bash ../scripts/mutation_test_command.sh',
}) =>
    '<mutations version="1.2">\n'
    '<files>\n'
    '${files.map((String f) => '<file>$f</file>').join('\n')}\n'
    '</files>\n'
    '<commands>\n'
    '<command group="test">$command</command>\n'
    '</commands>\n'
    '</mutations>\n';

void main() {
  group('mutation scope delta (scripts/mutation_scope_delta.sh)', () {
    late Directory root;
    late String script;

    setUp(() {
      script = '$_repoRoot/scripts/mutation_scope_delta.sh';
      root = Directory.systemTemp.createTempSync('zorphy_scope_delta_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      _write(root, 'README.md', '# base\n');
      _write(root, 'zorphy/lib/src/aaa.dart', '// aaa\n');
      _write(
        root,
        'zorphy/mutation-scope.xml',
        _manifest(files: ['lib/src/aaa.dart', 'lib/src/mmm.dart']),
      );
      _write(
        root,
        'zorphy/mutation-sweep-backlog.txt',
        'zorphy/lib/src/zzz.dart\tslow\n',
      );
      _write(root, 'zorphy/mutation-weights.txt', 'lib/src/aaa.dart 27\n');
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'base']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    String commit(Map<String, String> files, String message) {
      files.forEach(
        (String path, String content) => _write(root, path, content),
      );
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', message]);
      return _run(root, ['git', 'rev-parse', 'HEAD']);
    }

    /// Runs the script against `base...HEAD` and returns its stdout.
    ProcessResult delta(String base) =>
        Process.runSync('bash', [script, base], workingDirectory: root.path);

    /// Runs the script with `--gated-prefix <prefix>`, the shape zorphy's two
    /// gates use over one diff.
    ProcessResult deltaPrefixed(String base, String prefix) => Process.runSync(
      'bash',
      [script, base, '--gated-prefix', prefix],
      workingDirectory: root.path,
    );

    test('a scoped source change requires the sweep', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({'zorphy/lib/src/aaa.dart': '// aaa, changed\n'}, 'lib change');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('a docs-only change does not require the sweep', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({'docs/notes.md': '# notes\n'}, 'docs only');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=false');
    });

    test('a manifest edit that judges the same files by the same command does not require the sweep', () {
      // The #817 shape: blank lines and entry order, nothing else.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '\n'
            '<file>lib/src/mmm.dart</file>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'manifest formatting only');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(
        (result.stdout as String).trim(),
        'required=false',
        reason: 'a reordered manifest judges the same mutants',
      );
      expect(result.stderr as String, contains('judges the same files'));
    });

    test('a manifest that gains a file requires the sweep', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml': _manifest(
          files: ['lib/src/aaa.dart', 'lib/src/mmm.dart', 'lib/src/zzz.dart'],
        ),
      }, 'manifest widens');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('different file set'));
    });

    test(
      'a manifest that runs a different test command requires the sweep',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        commit({
          'zorphy/mutation-scope.xml': _manifest(
            files: ['lib/src/aaa.dart', 'lib/src/mmm.dart'],
            command: 'bash ../scripts/mutation_test_command.sh --only aaa',
          ),
        }, 'manifest narrows the command');

        final result = delta(base);

        expect(result.exitCode, 0);
        expect((result.stdout as String).trim(), 'required=true');
        expect(result.stderr as String, contains('different test command'));
      },
    );

    test('a manifest deleted in this diff requires the sweep', () {
      // The fail-open the review found: the old script blanked both sides when
      // the worktree read failed, so a removed manifest read SAME. Removal is
      // a scope change — the sweep that covered it must run. The default
      // manifest list must also still pick up a manifest the base had and the
      // diff removed, or the deletion would never be judged at all.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      _git(root, ['rm', '-q', 'zorphy/mutation-scope.xml']);
      _git(root, ['commit', '-q', '-m', 'manifest removed']);

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('added or removed'));
    });

    test('a zero-byte manifest deleted in this diff requires the sweep', () {
      // The hole the review found: an empty base blob and a missing worktree
      // file both read as "", so the old logic answered SAME. Absence decided
      // by existence, not content — the deletion is a scope change.
      commit({'zorphy/mutation-scope.xml': ''}, 'manifest zeroed');
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      _git(root, ['rm', '-q', 'zorphy/mutation-scope.xml']);
      _git(root, ['commit', '-q', '-m', 'zero-byte manifest removed']);

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('added or removed'));
    });

    test('a manifest that is not valid UTF-8 fails closed', () {
      // The second half of the fail-open family: a decode error used to escape
      // the OSError-only handler and exit without a required= line. It must
      // answer DIFF and fail closed instead.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final bytes = <int>[
        ..._manifest(files: ['lib/src/aaa.dart']).codeUnits,
      ]..[0] = 0xff;
      File('${root.path}/zorphy/mutation-scope.xml').writeAsBytesSync(bytes);
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'manifest invalid utf8']);

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('not valid XML'));
    });

    test('reordering <commands> rungs requires the sweep', () {
      // The rung ladder is ordered: a reorder changes what runs, so the digest
      // must not ignore it (review finding on #1530).
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '<command group="analyze">dart analyze</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'rungs in order');
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="analyze">dart analyze</command>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'rungs reordered');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('different test command'));
    });

    test('a reordered file set with a changed command judges the command, not the file set', () {
      // The files list is reported sorted, so a reorder that also changes the
      // command names the real change instead of a spurious file-set one
      // (review finding on #1530).
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh --new</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'files reordered and command changed');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('different test command'));
      expect(result.stderr as String, isNot(contains('different file set')));
    });

    test('a manifest that only adds a commented-out <file> does not require the sweep', () {
      // A commented-out entry is not a file the sweep judges (issue #114): the
      // digest drops comments, so the manifest still reads SAME.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<!-- <file>lib/src/zzz.dart</file> -->\n'
            '<file>lib/src/mmm.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'commented-out file added');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=false');
    });

    test('a manifest that gains a judged element outside the file set requires the sweep', () {
      // The digest covers more than <files>: a <directories> entry changes what
      // is swept even with the same file list and command, and the verdict is
      // the scope/command one, not the file-set one.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '<file>lib/src/mmm.dart</file>\n'
            '</files>\n'
            '<directories>\n'
            '<directory>lib/src/extra</directory>\n'
            '</directories>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '</commands>\n'
            '</mutations>\n',
      }, 'manifest gains a directory');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('different scope or command'));
    });

    test('a manifest that is not valid XML fails closed', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-scope.xml':
            '<mutations version="1.2">\n'
            '<files>\n'
            '<file>lib/src/aaa.dart</file>\n'
            '</files>\n'
            '<commands>\n'
            '<command group="test">bash ../scripts/mutation_test_command.sh</command>\n'
            '</commands>\n'
            '</mutations>\n'
            '<oops>',
      }, 'manifest malformed');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=true');
      expect(result.stderr as String, contains('not valid XML'));
    });

    test('a backlog registry change requires the sweep', () {
      // The shard job's old inline regex could not see this one at all.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-sweep-backlog.txt':
            'zorphy/lib/src/zzz.dart\tslow\n'
            'zorphy/lib/src/yyy.dart\tslow too\n',
      }, 'backlog gains a row');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('editing the annotation suite script requires the sweep (#1441 AC5)', () {
      // The annotation suite is a ladder step (issue #1441): editing it changes
      // what the fast phase runs, so it must re-prove the sweep.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'scripts/mutation_annotation_suite.sh':
            '#!/usr/bin/env bash\n'
            'exec dart test -j 2\n',
      }, 'annotation suite edit');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('the deleted mutation_tree_guard.sh is no longer gated (#1441 AC5)', () {
      // The repo-side tree guard was deleted (the gate moved into
      // zmutation_gate tree-guard); it must not sit in the delta's gate-script
      // alternation any more, or the list would name a file that does not exist.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'scripts/mutation_tree_guard.sh': '#!/usr/bin/env bash\n',
      }, 'deleted tree guard');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect(
        (result.stdout as String).trim(),
        'required=false',
        reason: 'the deleted tree_guard.sh is not a gate script any more',
      );
    });

    test('--gated-prefix keeps a sibling package\'s change out of this gate', () {
      // zorphy runs two gates over one diff: the package and the migrator. A
      // change under `zorphy_migrator/lib/` must not fire the zorphy sweep —
      // seventeen shards re-proving 2,564 mutants for a file the zorphy scope
      // does not even list.
      _write(root, 'zorphy/lib/src/aaa.dart', '// aaa\n');
      _write(root, 'zorphy_migrator/lib/src/rw.dart', '// rw\n');
      final base = commit({
        'zorphy/lib/src/aaa.dart': '// aaa\n',
        'zorphy_migrator/lib/src/rw.dart': '// rw\n',
      }, 'two packages');
      // The commit exists to move HEAD past the change; the script reads the diff
      // itself, so the sha is not used here.
      commit({
        'zorphy_migrator/lib/src/rw.dart': '// rw, changed\n',
      }, 'migrator only');

      ProcessResult runScoped(List<String> prefixes) =>
          Process.runSync('bash', [
            script,
            base,
            'zorphy/mutation-scope.xml',
            for (final String prefix in prefixes) ...['--gated-prefix', prefix],
          ], workingDirectory: root.path);

      final zorphyLane = runScoped(['zorphy/', 'zorphy_annotation/']);
      final migratorLane = runScoped(['zorphy_migrator/']);

      expect(zorphyLane.exitCode, 0, reason: zorphyLane.stderr.toString());
      expect(
        (zorphyLane.stdout as String).trim(),
        'required=false',
        reason: 'a migrator change is not the zorphy package\'s verdict',
      );
      expect(migratorLane.exitCode, 0, reason: migratorLane.stderr.toString());
      expect((migratorLane.stdout as String).trim(), 'required=true');

      // Without a prefix the script answers for the whole repository, which is
      // what a single-package repo (zuraffa_core) wants.
      final repoWide = Process.runSync('bash', [
        script,
        base,
      ], workingDirectory: root.path);
      expect((repoWide.stdout as String).trim(), 'required=true');
    });

    test('a weights-table change requires the sweep', () {
      // The partition is computed FROM this table, so a table-only edit changes
      // which slice owns what: the plan the aggregate holds the shards to is
      // stale the moment a mass moves. A diff that reaches no scoped source
      // still changed the proof, so it must re-prove it (issue #856).
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-weights.txt': 'lib/src/aaa.dart 28\n',
      }, 'weights move');

      final result = delta(base);

      expect(result.exitCode, 0);
      expect(
        (result.stdout as String).trim(),
        'required=true',
        reason: 'the shard plan reads the table the diff just changed',
      );
    });

    test('a weights table inside the gated prefix requires the sweep', () {
      // zorphy keeps `zorphy/mutation-weights.txt`, so a partition edit belongs
      // to the gate whose prefix holds it — that gate re-plans, nobody else.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-weights.txt': 'lib/src/aaa.dart 28\n',
      }, 'scoped weights move');

      final result = deltaPrefixed(base, 'zorphy/');

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('a weights table outside the gated prefix does not require the sweep', () {
      // The other half of the rule: a partition edit another gate owns must not
      // schedule this gate's sweep over mutants it judges identically.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy_migrator/mutation-weights.txt': 'lib/src/aaa.dart 28\n',
      }, 'sibling weights move');

      final result = deltaPrefixed(base, 'zorphy/');

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(
        (result.stdout as String).trim(),
        'required=false',
        reason: 'the table belongs to zorphy_migrator, not to the zorphy gate',
      );
    });

    test('a mutation-exclusions.txt change requires the sweep', () {
      // The #114 mass alternation: the exclusion registry changes what is
      // swept, so it gates like a source.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy/mutation-exclusions.txt': 'lib/src/aaa.dart\n',
      }, 'exclusions gain a row');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('a pubspec.lock change requires the sweep', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({'zorphy/pubspec.lock': '# lock\n'}, 'lockfile touched');

      final result = delta(base);

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=true');
    });

    test('a gated mass file outside the prefix does not fire the sibling gate', () {
      // The mass alternation is prefix-scoped like the sources when a prefix is
      // given: zorphy_migrator/mutation-exclusions.txt is not the zorphy gate's.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      commit({
        'zorphy_migrator/mutation-exclusions.txt': 'lib/src/aaa.dart\n',
      }, 'sibling exclusions');

      final result = deltaPrefixed(base, 'zorphy/');

      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect((result.stdout as String).trim(), 'required=false');
    });

    test(
      'a scoped weights table still gates its own prefix, not the sibling',
      () {
        // Both halves in one diff: the gate that owns a table answers true, the
        // one that does not answers false — the difference a repo-wide match
        // cannot make.
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        commit({
          'zorphy/mutation-weights.txt': 'lib/src/aaa.dart 28\n',
          'zorphy_migrator/mutation-weights.txt': 'lib/src/aaa.dart 28\n',
        }, 'both tables move');

        expect(
          (deltaPrefixed(base, 'zorphy/').stdout as String).trim(),
          'required=true',
        );
        expect(
          (deltaPrefixed(base, 'zorphy_migrator/').stdout as String).trim(),
          'required=true',
        );
        expect(
          (deltaPrefixed(base, 'zorphy_annotation/').stdout as String).trim(),
          'required=false',
        );
      },
    );

    test('an unresolvable base fails closed with exit 2', () {
      final result = delta('no-such-ref');

      expect(result.exitCode, 2);
      expect(result.stderr as String, contains('cannot resolve base ref'));
    });

    test('a missing base argument fails closed with exit 2', () {
      final result = Process.runSync('bash', [
        script,
      ], workingDirectory: root.path);

      expect(result.exitCode, 2);
    });
  });
}
