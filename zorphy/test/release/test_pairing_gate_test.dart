import 'dart:io';

import 'package:test/test.dart';

/// The mechanical 1:1 source/test pairing gate (AGENTS.md §3.9, issue #1118).
///
/// The rule was review-enforced only: a hand-written source under a package's
/// `lib/` owes a mirrored asserting test, but nothing asserted the file names.
/// `scripts/check_test_pairing.sh` makes it mechanical for new/changed sources
/// over a grandfathered baseline that MAY ONLY SHRINK, so backfilling the
/// existing tree is its own chore while a new unpaired source cannot land.
///
/// These tests build a throwaway git repo and exercise the SAME script CI
/// runs: the pairing path mapping, the structural assertion check, the
/// exemptions, and both directions of the baseline discipline.

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

/// Runs [command] in [root], returning the trimmed stdout.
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

/// Writes [content] to [relative] under [root], creating parents.
void _write(Directory root, String relative, String content) {
  File('${root.path}/$relative')
    ..createSync(recursive: true)
    ..writeAsStringSync(content);
}

/// A paired test that asserts: a `test(` declaration and an `expect(`.
const _assertingTest = '''
import 'package:test/test.dart';

void main() {
  test('placeholder', () {
    expect(1 + 1, 2);
  });
}
''';

/// A paired test file that declares nothing and asserts nothing.
const _vacuousTest = '''
// nothing here yet
void main() {}
''';

void main() {
  group('test-pairing gate (issue #1118)', () {
    late Directory root;
    late String gateScript;

    setUp(() {
      gateScript = '$_repoRoot/scripts/check_test_pairing.sh';
      root = Directory.systemTemp.createTempSync('zorphy_pairing_gate_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      _write(root, 'zorphy/pubspec.yaml', 'name: zorphy\n');
      _write(root, 'zorphy/lib/src/placeholder.dart', '// base\n');
      _write(root, 'test-pairing-baseline.txt', '# empty baseline\n');
      _write(root, 'README.md', '# base\n');
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', 'base']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    /// Commits [files] (relative path -> content) and returns the commit sha.
    String commit(Map<String, String> files, String message) {
      for (final entry in files.entries) {
        _write(root, entry.key, entry.value);
      }
      _git(root, ['add', '-A']);
      _git(root, ['commit', '-q', '-m', message]);
      return _run(root, ['git', 'rev-parse', 'HEAD']);
    }

    ProcessResult runGate({String? base, String? head, bool all = false}) {
      final args = <String>[
        gateScript,
        if (all) '--all',
        if (base != null) ...['--base', base],
        if (head != null) ...['--head', head],
      ];
      return Process.runSync('bash', args, workingDirectory: root.path);
    }

    String output(ProcessResult result) => '${result.stdout}\n${result.stderr}';

    test('a new unpaired source FAILS the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/unpaired.dart': 'class Unpaired {}\n',
      }, 'feat: add an unpaired source');

      final result = runGate(base: base, head: head);
      final out = output(result);

      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('unpaired source: zorphy/lib/src/unpaired.dart'));
      expect(out, contains('zorphy/test/unpaired_test.dart'));
    });

    test('a new source with a mirrored asserting test PASSES the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/paired.dart': 'class Paired {}\n',
        'zorphy/test/paired_test.dart': _assertingTest,
      }, 'feat: add a paired source');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });

    test('a paired test with no assertion FAILS the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/vacuous.dart': 'class Vacuous {}\n',
        'zorphy/test/vacuous_test.dart': _vacuousTest,
      }, 'feat: add a vacuous pair');

      final result = runGate(base: base, head: head);
      final out = output(result);

      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('unpaired source: zorphy/lib/src/vacuous.dart'));
    });

    test('the lib/src prefix is stripped and lib/src is optional', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/validator.dart': 'class Validator {}\n',
        'zorphy/test/validator_test.dart': _assertingTest,
        'zorphy/lib/src/deep/nested/thing.dart': 'class Thing {}\n',
        'zorphy/test/deep/nested/thing_test.dart': _assertingTest,
      }, 'feat: add pairs at both depths');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });

    test('generated parts and export-only barrels are exempt', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/model.g.dart': '// generated\n',
        'zorphy/lib/src/model.zorphy.dart': '// generated\n',
        'zorphy/lib/zorphy.dart': "export 'src/placeholder.dart';\n",
      }, 'feat: add generated output and a barrel');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });

    test('a changed unpaired source listed in the baseline FAILS (must un-grandfather)', () {
      final base = commit({
        'test-pairing-baseline.txt':
            '# grandfathered\nzorphy/lib/src/placeholder.dart\n',
      }, 'chore: grandfather the source');
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, still unpaired\n',
      }, 'chore: change the grandfathered source');

      final result = runGate(base: base, head: head);
      final out = output(result);

      // AGENTS.md §3.9: the PR that touches an unpaired source un-grandfathers
      // it. A modified source that is still in the baseline and still unpaired
      // must not slip through — the gate now forces the pair (or the revert).
      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('still grandfathered and unpaired'), reason: out);
      expect(out, contains('placeholder.dart'), reason: out);
    });

    test(
      'a new file may be grandfathered via a new baseline entry (split part)',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/lib/src/split_part.dart': 'class SplitPart {}\n',
          'test-pairing-baseline.txt':
              '# grandfathered\nzorphy/lib/src/split_part.dart\n',
        }, 'chore: grandfather a new split part');

        final result = runGate(base: base, head: head);
        expect(result.exitCode, 0, reason: output(result));
      },
    );

    test(
      'the baseline may not grow: an existing source gaining an entry FAILS',
      () {
        // The defect: the old gate checked only cardinality (HEAD > BASE), so a
        // 1-for-1 swap — or growing the baseline with an EXISTING source — passed.
        // A new baseline entry naming a file that already exists at the merge
        // base is growth on the existing set and must fail (set-subset).
        final base = commit({
          'zorphy/lib/src/existing.dart': 'class Existing {}\n',
        }, 'base: an existing unpaired source');
        final head = commit({
          'test-pairing-baseline.txt':
              '# grandfathered\nzorphy/lib/src/existing.dart\n',
        }, 'chore: add an existing source to the baseline');

        final result = runGate(base: base, head: head);
        final out = output(result);

        expect(result.exitCode, isNot(0), reason: out);
        expect(
          out,
          contains('gained an entry for an existing source'),
          reason: out,
        );
      },
    );

    test('a run from a subdirectory audits the same changed sources', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/unpaired.dart': 'class Unpaired {}\n',
      }, 'feat: add an unpaired source');

      final result = Process.runSync('bash', [
        gateScript,
        '--base',
        base,
        '--head',
        head,
      ], workingDirectory: '${root.path}/zorphy');
      final out = output(result);

      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('unpaired source: zorphy/lib/src/unpaired.dart'));
    });

    test('multi-line exports and block comments still count as a barrel', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/barrel.dart': '''
/* A header
   spanning lines. */
export 'src/placeholder.dart'
    hide checked;
export 'src/other.dart'; // trailing comment
''',
      }, 'feat: add a wrapped barrel');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });

    test('expectLater counts as an assertion', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/async.dart': 'class Async {}\n',
        'zorphy/test/async_test.dart': '''
import 'package:test/test.dart';

void main() {
  test('async', () async {
    await expectLater(Future.value(1), completion(1));
  });
}
''',
      }, 'feat: add an async assertion pair');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });

    test('the baseline only shrinks: a now-paired entry FAILS', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'test-pairing-baseline.txt': 'zorphy/lib/src/placeholder.dart\n',
        'zorphy/test/placeholder_test.dart': _assertingTest,
      }, 'feat: pair a grandfathered source');

      final result = runGate(base: base, head: head);
      final out = output(result);

      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('source is now paired'));
    });

    test('a baseline entry whose source was deleted FAILS', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'test-pairing-baseline.txt': 'zorphy/lib/src/gone.dart\n',
      }, 'chore: baseline a source that does not exist');

      final result = runGate(base: base, head: head);
      final out = output(result);

      expect(result.exitCode, isNot(0), reason: out);
      expect(out, contains('source does not exist'));
    });

    test('--all audits the whole tree against the baseline', () {
      final unpaired = runGate(all: true);
      expect(unpaired.exitCode, isNot(0), reason: output(unpaired));
      expect(
        output(unpaired),
        contains('unpaired source: zorphy/lib/src/placeholder.dart'),
      );

      _write(
        root,
        'test-pairing-baseline.txt',
        'zorphy/lib/src/placeholder.dart\n',
      );
      final grandfathered = runGate(all: true);
      expect(grandfathered.exitCode, 0, reason: output(grandfathered));
    });

    test('a changed file outside a package lib is ignored', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'README.md': '# changed\n',
        'zorphy/test/loose_test.dart': _assertingTest,
      }, 'docs: change nothing in lib');

      final result = runGate(base: base, head: head);
      expect(result.exitCode, 0, reason: output(result));
    });
  });
}
