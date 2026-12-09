import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// The sweep must leave the working tree as it found it (issue #820).
///
/// `mutation_test` writes each mutant into the real source file, runs the
/// command, then rewrites the original. Termination between those two writes
/// skips the restore — a timeout, a `Ctrl-C`, a bounded-command wrapper sending
/// SIGTERM — and the mutant stays in the tracked tree, indistinguishable from
/// an author's edit. A *completed* sweep leaves the last mutant behind the same
/// way, and a restarted sweep then reads that leftover as the ORIGINAL and
/// reports a real source line as an undetected mutation of it.
///
/// `scripts/mutation_tree_guard.sh` is the one authority for that contract, and
/// these tests build a throwaway git repo to assert it: the guard refuses to
/// start on an already-mutated tree (the exact state a restarted sweep
/// inherits), and it restores the swept paths on exit — including the SIGTERM
/// exit the incident reported — failing closed with the offending path.
///
/// The wiring is asserted too: `scripts/mutation_gate.sh --run` must go through
/// the guard, so a sweep it drives cannot leave a mutant behind.
const String _mutant = '// MUTANT — mutation_test was killed here\n';
const String _original = '// original\n';

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _run(Directory root, List<String> command, {Map<String, String>? env}) {
  final result = Process.runSync(
    command.first,
    command.sublist(1),
    workingDirectory: root.path,
    environment: env,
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

String _read(Directory root, String relative) =>
    File('${root.path}/$relative').readAsStringSync();

void main() {
  group('mutation tree guard (issue #820)', () {
    late Directory root;
    late String guard;

    setUp(() {
      guard = '$_repoRoot/scripts/mutation_tree_guard.sh';
      root = Directory.systemTemp.createTempSync('zorphy_mutation_guard_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      _write(root, 'zorphy/lib/src/swept.dart', _original);
      _write(root, 'zorphy/test/swept_test.dart', '// test\n');
      _write(root, 'README.md', '# base\n');
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'base']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    /// Runs the guard against [paths] at [root], returning the raw result.
    ProcessResult runGuard(List<String> args) => Process.runSync('bash', [
      guard,
      '--root',
      root.path,
      ...args,
    ], workingDirectory: root.path);

    /// Leaves the swept file holding a mutant, as an interrupted sweep does.
    void writeMutant() => _write(root, 'zorphy/lib/src/swept.dart', _mutant);

    String status(String path) =>
        _run(root, ['git', 'status', '--porcelain', '--', path]);

    test('--check passes on a clean swept tree', () {
      final result = runGuard(['--check', 'zorphy/lib']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect('${result.stdout}${result.stderr}', isEmpty);
    });

    test('--check refuses an already-mutated tree, naming the path', () {
      // This is the state a RESTARTED sweep inherits: the leftover mutant is
      // read as the original, and the real source line is then reported as a
      // survivor. Refusing to start is the cheap half of the fix.
      writeMutant();
      final result = runGuard(['--check', 'zorphy/lib']);
      expect(
        result.exitCode,
        3,
        reason:
            'a dirty swept tree must fail closed:\n'
            '${result.stdout}${result.stderr}',
      );
      expect(
        '${result.stdout}${result.stderr}',
        contains('zorphy/lib/src/swept.dart'),
      );
    });

    test('--check ignores dirt outside the swept paths', () {
      // An author's unrelated edit is not the guard's business — only the
      // paths the sweep is about to write into are.
      _write(root, 'zorphy/test/swept_test.dart', '// edited\n');
      final result = runGuard(['--check', 'zorphy/lib']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    });

    test('--restore puts the swept file back byte-identically', () {
      writeMutant();
      final result = runGuard(['--restore', 'zorphy/lib']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(_read(root, 'zorphy/lib/src/swept.dart'), _original);
      expect(status('zorphy/lib/src/swept.dart'), isEmpty);
    });

    test('--restore fails closed when it cannot restore a path', () {
      // An untracked file under a swept path has no commit to restore from:
      // the guard must say so instead of reporting a clean tree.
      _write(root, 'zorphy/lib/src/untracked.dart', _mutant);
      final result = runGuard(['--restore', 'zorphy/lib']);
      expect(
        result.exitCode,
        4,
        reason:
            'an unrestorable path must fail closed:\n'
            '${result.stdout}${result.stderr}',
      );
      expect(
        '${result.stdout}${result.stderr}',
        contains('zorphy/lib/src/untracked.dart'),
      );
    });

    test('--root alone is a usage error, not an unbound variable', () {
      // The header documents `2 = usage error`, and that is the code the gate
      // and the ratchet branch on; `set -u` must not answer 1 instead.
      final result = Process.runSync('bash', [guard, '--root']);
      expect(
        result.exitCode,
        2,
        reason:
            'a missing value must reach usage():\n'
            '${result.stdout}${result.stderr}',
      );
      expect(result.stderr, contains('usage:'));
    });

    test('refuses a --root that is not a git work tree, on every mode', () {
      // A guard that reports "clean" over a tree it cannot read is worse than
      // no guard, and `mutation_gate.sh` hands the guard exactly this shape
      // when `git rev-parse --show-toplevel` fails: a sweep there would run
      // UNGUARDED and report success, leaving its mutant behind.
      final plain = Directory.systemTemp.createTempSync('zorphy_guard_plain_');
      addTearDown(() => plain.deleteSync(recursive: true));
      _write(plain, 'zorphy/lib/src/swept.dart', _mutant);
      final marker = '${plain.path}/ran';

      final modes = <String, ProcessResult>{
        '--check': Process.runSync('bash', [
          guard,
          '--root',
          plain.path,
          '--check',
          'zorphy/lib',
        ]),
        '--restore': Process.runSync('bash', [
          guard,
          '--root',
          plain.path,
          '--restore',
          'zorphy/lib',
        ]),
        '--exec': Process.runSync('bash', [
          guard,
          '--root',
          plain.path,
          '--exec',
          'zorphy/lib',
          '--',
          'bash',
          '-c',
          'touch "$marker"',
        ]),
      };

      for (final entry in modes.entries) {
        expect(
          entry.value.exitCode,
          2,
          reason:
              '${entry.key} must refuse a root it cannot read:\n'
              '${entry.value.stdout}${entry.value.stderr}',
        );
        expect(
          entry.value.stderr,
          contains('not a git work tree'),
          reason: '${entry.key} must say why it refused',
        );
      }
      expect(
        File(marker).existsSync(),
        isFalse,
        reason: 'the sweep must not run against an unreadable root',
      );
      expect(
        _read(plain, 'zorphy/lib/src/swept.dart'),
        _mutant,
        reason: 'and it must not "restore" a tree it cannot read',
      );
    });

    test('refuses a --root that does not exist', () {
      final missing = '${root.path}/does-not-exist';
      final result = Process.runSync('bash', [
        guard,
        '--root',
        missing,
        '--check',
        'zorphy/lib',
      ]);
      expect(
        result.exitCode,
        2,
        reason:
            'an unusable root must fail closed:\n'
            '${result.stdout}${result.stderr}',
      );
    });

    test('--exec restores the tree and propagates the command status', () {
      final result = runGuard([
        '--exec',
        'zorphy/lib',
        '--',
        'bash',
        '-c',
        'printf "%s" "${_mutant}" > zorphy/lib/src/swept.dart; exit 7',
      ]);
      expect(
        result.exitCode,
        7,
        reason:
            'the command status must survive the guard:\n'
            '${result.stdout}${result.stderr}',
      );
      expect(_read(root, 'zorphy/lib/src/swept.dart'), _original);
    });

    test('--exec refuses to start on a mutated tree', () {
      writeMutant();
      final marker = '${root.path}/ran';
      final result = runGuard([
        '--exec',
        'zorphy/lib',
        '--',
        'bash',
        '-c',
        'touch "$marker"',
      ]);
      expect(result.exitCode, 3, reason: '${result.stdout}${result.stderr}');
      expect(
        File(marker).existsSync(),
        isFalse,
        reason: 'the sweep must not run at all on a mutated tree',
      );
    });

    test(
      '--exec restores the tree when the guard is SIGTERMed mid-sweep',
      () async {
        // The incident exactly: the sweep is killed while a mutant holds the
        // file. The child writes the mutant and then hangs, so the guard is
        // terminated — never after the sweep finished.
        final process = await Process.start('bash', [
          guard,
          '--root',
          root.path,
          '--exec',
          'zorphy/lib',
          '--',
          'bash',
          '-c',
          'printf "%s" "${_mutant}" > zorphy/lib/src/swept.dart; sleep 60',
        ], workingDirectory: root.path);
        final stderrText = process.stderr.transform(utf8.decoder).join();
        final stdoutText = process.stdout.transform(utf8.decoder).join();

        // Wait until the mutant is actually in the tree, then interrupt.
        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (status('zorphy/lib/src/swept.dart').isEmpty) {
          if (DateTime.now().isAfter(deadline)) {
            process.kill(ProcessSignal.sigkill);
            fail('the sweep never wrote the mutant — nothing to interrupt');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        process.kill(ProcessSignal.sigterm);
        final exitCode = await process.exitCode;
        await stderrText;
        await stdoutText;

        expect(
          _read(root, 'zorphy/lib/src/swept.dart'),
          _original,
          reason: 'an interrupted sweep must leave the tree as it found it',
        );
        expect(status('zorphy/lib/src/swept.dart'), isEmpty);
        expect(
          exitCode,
          isNot(0),
          reason: 'an interrupted sweep must not report success',
        );
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test('--restore handles a path git would quote', () {
      // Git octal-escapes a non-ASCII name in its default status output, and
      // the escaped spelling is not the path `git checkout` needs back.
      _git(root, ['config', 'core.quotepath', 'true']);
      _write(root, 'zorphy/lib/café.dart', _original);
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'unicode']);
      _write(root, 'zorphy/lib/café.dart', _mutant);
      final result = runGuard(['--restore', 'zorphy/lib']);
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(_read(root, 'zorphy/lib/café.dart'), _original);
      expect(status('zorphy/lib/café.dart'), isEmpty);
    });

    test(
      '--exec restores the tree when the guard is SIGINTed mid-sweep',
      () async {
        // An asynchronous child in a shell without job control ignores INT,
        // so a forwarded INT that leaves the sweep running would restore the
        // tree under a live writer.
        final process = await Process.start('bash', [
          guard,
          '--root',
          root.path,
          '--exec',
          'zorphy/lib',
          '--',
          'bash',
          '-c',
          'printf "%s" "${_mutant}" > zorphy/lib/src/swept.dart; sleep 60',
        ], workingDirectory: root.path);
        final stderrText = process.stderr.transform(utf8.decoder).join();
        final stdoutText = process.stdout.transform(utf8.decoder).join();

        final deadline = DateTime.now().add(const Duration(seconds: 20));
        while (status('zorphy/lib/src/swept.dart').isEmpty) {
          if (DateTime.now().isAfter(deadline)) {
            process.kill(ProcessSignal.sigkill);
            fail('the sweep never wrote the mutant — nothing to interrupt');
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        process.kill(ProcessSignal.sigint);
        final exitCode = await process.exitCode.timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            process.kill(ProcessSignal.sigkill);
            fail('the forwarded INT did not stop the sweep');
          },
        );
        await stderrText;
        await stdoutText;

        expect(
          _read(root, 'zorphy/lib/src/swept.dart'),
          _original,
          reason: 'an interrupted sweep must leave the tree as it found it',
        );
        expect(status('zorphy/lib/src/swept.dart'), isEmpty);
        expect(exitCode, isNot(0));
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test('mutation_gate.sh --measure-weights restores through the guard', () {
      // The census runs mutation_test too (with a no-op command), so it writes
      // mutants exactly like --run and must be guarded the same way.
      final bin = Directory('${root.path}/fake-bin')..createSync();
      final fakeDart = File('${bin.path}/dart')
        ..writeAsStringSync(
          '#!/usr/bin/env bash\n'
          'root="\${MUTATION_ROOT:?}"\n'
          'printf "%s" "\$MUTANT" > "\$root/zorphy/lib/src/swept.dart"\n'
          'exit 0\n',
        );
      Process.runSync('chmod', ['+x', fakeDart.path]);
      final env = Map<String, String>.of(Platform.environment)
        ..['PATH'] = '${bin.path}:${Platform.environment['PATH']}'
        ..['MUTANT'] = _mutant
        ..['MUTATION_ROOT'] = root.path;

      final result = Process.runSync(
        'bash',
        [
          '$_repoRoot/scripts/mutation_gate.sh',
          '--measure-weights',
          'zorphy/mutation-weights.txt',
          '--out',
          'zorphy/mutation-out',
        ],
        workingDirectory: root.path,
        environment: env,
      );
      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(
        _read(root, 'zorphy/lib/src/swept.dart'),
        _original,
        reason: 'a census-driven sweep must not leave the mutant behind',
      );
    });

    test('mutation_gate.sh --run restores the tree through the guard', () {
      // A `dart` stand-in on PATH that does exactly what mutation_test does:
      // writes the mutant into the swept source and never restores it.
      final bin = Directory('${root.path}/fake-bin')..createSync();
      final fakeDart = File('${bin.path}/dart')
        ..writeAsStringSync(
          '#!/usr/bin/env bash\n'
          'root="\${MUTATION_ROOT:?}"\n'
          'printf "%s" "\$MUTANT" > "\$root/zorphy/lib/src/swept.dart"\n'
          'exit 0\n',
        );
      Process.runSync('chmod', ['+x', fakeDart.path]);
      final env = Map<String, String>.of(Platform.environment)
        ..['PATH'] = '${bin.path}:${Platform.environment['PATH']}'
        ..['MUTANT'] = _mutant
        ..['MUTATION_ROOT'] = root.path;

      final result = Process.runSync(
        'bash',
        [
          '$_repoRoot/scripts/mutation_gate.sh',
          '--run',
          'zorphy/mutation-scope.xml',
          '--out',
          'zorphy/mutation-out',
        ],
        workingDirectory: root.path,
        environment: env,
      );
      expect(
        result.exitCode,
        0,
        reason:
            'the gate itself must still report the sweep result:\n'
            '${result.stdout}${result.stderr}',
      );
      expect(
        _read(root, 'zorphy/lib/src/swept.dart'),
        _original,
        reason: 'a gate-driven sweep must not leave the mutant behind',
      );
    });

    test('mutation_gate.sh without --run does not touch a dirty tree', () {
      // Grading a report is a read of an existing sweep: it must never
      // rewrite the author's working tree.
      _write(
        root,
        'zorphy/mutation-scope.xml',
        '<mutations version="1.2">'
            '<files><file>lib/src/swept.dart</file></files>'
            '<commands><command group="test">true</command></commands>'
            '</mutations>',
      );
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'scope']);
      writeMutant();
      Process.runSync('bash', [
        '$_repoRoot/scripts/mutation_gate.sh',
        '--base',
        'HEAD',
        '--head',
        'HEAD',
        '--scope',
        'zorphy/mutation-scope.xml',
      ], workingDirectory: root.path);
      expect(
        _read(root, 'zorphy/lib/src/swept.dart'),
        _mutant,
        reason: 'a non-sweeping invocation must leave the tree alone',
      );
    });
  });
}
