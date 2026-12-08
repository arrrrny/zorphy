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
