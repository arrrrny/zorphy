import 'dart:io';

import 'package:test/test.dart';

final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

String _read(String relative) =>
    File('$_repoRoot/$relative').readAsStringSync();

/// Real mutation_test 1.8.1 xunit shape (xunit_report.dart): a KILLED mutant is
/// a bare `<testcase>` with NO child; an undetected survivor carries
/// `<failure type="undetected">`; a blocked (timeout/notCovered) mutant carries
/// `<error>`. `total` = testcases for the file (mutants generated), which
/// depends on the PRODUCTION file, not the test count.
String _report(List<String> fileLines) =>
    '<testsuites><testsuite>\n${fileLines.join('\n')}\n</testsuite></testsuites>';

/// Killed mutant — bare testcase, no child element (the real shape).
String _killed(String name, String cls) =>
    '<testcase name="$name" classname="$cls"/>';

/// Undetected survivor — carries `<failure type="undetected">`.
String _survived(String name, String cls) =>
    '<testcase name="$name" classname="$cls"><failure type="undetected">x</failure></testcase>';

/// A kill-set test file that REFERENCES the scoped production file, so the
/// guard's FR-003 assertion count (`git grep -lF <file>` under zorphy/test)
/// finds it. [tests] is the number of `test(` cases; each carries one
/// `expect(`.
String _killSetTest(String productionFile, int tests) {
  final b = StringBuffer("import 'package:test/test.dart';\n")
    ..writeln('// covers $productionFile')
    ..writeln('void main() {');
  for (var i = 0; i < tests; i++) {
    b.writeln("  test('t$i', () { expect($i, $i); });");
  }
  b.writeln('}');
  return b.toString();
}

void main() {
  group('kill-set non-regression guard', () {
    late Directory root;

    void git(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: root.path);
      if (r.exitCode != 0) {
        fail('git ${args.join(' ')} failed: ${r.stdout}${r.stderr}');
      }
    }

    void commitAll(String message) {
      final r = Process.runSync('git', [
        'add',
        '-A',
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final c = Process.runSync('git', [
        'commit',
        '-q',
        '-m',
        message,
      ], workingDirectory: root.path);
      expect(c.exitCode, 0, reason: '${c.stdout}${c.stderr}');
    }

    Future<ProcessResult> runGuard({String headReport = 'head.xml'}) {
      return Process.run('bash', [
        '-c',
        'bash scripts/check_kill_set_non_regression.sh --base base --head head --base-report base.xml --head-report $headReport --scope mutation-scope.xml',
      ], workingDirectory: root.path);
    }

    setUp(() async {
      root = Directory.systemTemp.createTempSync('zorphy_kill_set_guard_');
      git(['init', '-q']);
      git(['config', 'user.email', 'test@example.com']);
      git(['config', 'user.name', 'Test']);
      git(['config', 'commit.gpgsign', 'false']);
      File('${root.path}/scripts/check_kill_set_non_regression.sh')
        ..createSync(recursive: true)
        ..writeAsStringSync(_read('scripts/check_kill_set_non_regression.sh'));
      File('${root.path}/mutation-scope.xml').writeAsStringSync(
        '<?xml version="1.0"?><mutations><files><file>lib/src/x.dart</file></files></mutations>',
      );
      File('${root.path}/lib/src/x.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('int x() => 1;\n');
      // Kill-set test file referencing the scoped production file; its
      // `test(`/`expect(` count is what FR-003 compares base->head (A5).
      File('${root.path}/zorphy/test/x_test.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync(_killSetTest('lib/src/x.dart', 2));
      commitAll('base');
      git(['branch', 'base']);
      git(['checkout', '-q', '-b', 'head']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    test('ships in scripts/', () {
      expect(
        File('$_repoRoot/scripts/check_kill_set_non_regression.sh')
            .existsSync(),
        isTrue,
      );
    });

    test(
      'A1: tests deleted (killed drops, total same) blocks and names the file',
      () async {
        File('${root.path}/base.xml').writeAsStringSync(
          _report([
            _killed('a', 'lib/src/x.dart'),
            _killed('b', 'lib/src/x.dart'),
          ]),
        );
        File('${root.path}/head.xml').writeAsStringSync(
          _report([
            _survived('a', 'lib/src/x.dart'),
            _survived('b', 'lib/src/x.dart'),
          ]),
        );
        commitAll('reports');

        final result = await runGuard();
        final out = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 1, reason: out);
        expect(out, contains('lib/src/x.dart'), reason: out);
        expect(out, contains('2'), reason: out);
      },
    );

    test('A2: reverting (coverage restored) passes', () async {
      final r = _report([
        _killed('a', 'lib/src/x.dart'),
        _killed('b', 'lib/src/x.dart'),
      ]);
      File('${root.path}/base.xml').writeAsStringSync(r);
      File('${root.path}/head.xml').writeAsStringSync(r);
      commitAll('same');

      final result = await runGuard();
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    });

    test('A3: only adding/strengthening tests (killed grows) passes', () async {
      File('${root.path}/base.xml')
          .writeAsStringSync(_report([_killed('a', 'lib/src/x.dart')]));
      File('${root.path}/head.xml').writeAsStringSync(
        _report([
          _killed('a', 'lib/src/x.dart'),
          _killed('b', 'lib/src/x.dart'),
        ]),
      );
      commitAll('strengthen');

      final result = await runGuard();
      final out = '${result.stdout}\n${result.stderr}';
      expect(result.exitCode, 0, reason: out);
      expect(out, isNot(contains('REGRESSION')), reason: out);
    });

    test(
      'A4: production simplified (total drops) is a simplification, passes',
      () async {
        File('${root.path}/base.xml').writeAsStringSync(
          _report([
            _killed('a', 'lib/src/x.dart'),
            _killed('b', 'lib/src/x.dart'),
          ]),
        );
        File('${root.path}/head.xml')
            .writeAsStringSync(_report([_killed('a', 'lib/src/x.dart')]));
        commitAll('simplify');

        final result = await runGuard();
        final out = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 0, reason: out);
        expect(out.toUpperCase(), contains('SIMPLIF'), reason: out);
      },
    );

    test(
      'A5: total unchanged but kill-set assertions shrink blocks (FR-003)',
      () async {
        // Mutant coverage is identical base->head (one killed mutant each), but
        // the kill-set test file loses an assertion — the silent reduction R2
        // exists to catch.
        final r = _report([_killed('a', 'lib/src/x.dart')]);
        File('${root.path}/base.xml').writeAsStringSync(r);
        File('${root.path}/head.xml').writeAsStringSync(r);
        File('${root.path}/zorphy/test/x_test.dart')
            .writeAsStringSync(_killSetTest('lib/src/x.dart', 1));
        commitAll('drop assertion');

        final result = await runGuard();
        final out = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 1, reason: out);
        expect(out, contains('lib/src/x.dart'), reason: out);
        expect(out, contains('assertion'), reason: out);
      },
    );

    test('A6: zero-mutant file both refs passes', () async {
      File('${root.path}/base.xml').writeAsStringSync(_report([]));
      File('${root.path}/head.xml').writeAsStringSync(_report([]));
      commitAll('zero');

      final result = await runGuard();
      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
    });

    test('A7: killed>0 drops to 0 killed (total same) blocks', () async {
      File('${root.path}/base.xml')
          .writeAsStringSync(_report([_killed('a', 'lib/src/x.dart')]));
      File('${root.path}/head.xml')
          .writeAsStringSync(_report([_survived('a', 'lib/src/x.dart')]));
      commitAll('drop to zero');

      final result = await runGuard();
      expect(result.exitCode, 1, reason: '${result.stdout}\n${result.stderr}');
      expect('${result.stdout}\n${result.stderr}', contains('lib/src/x.dart'));
    });

    test('A8: missing head report fails closed (exit 2)', () async {
      File('${root.path}/base.xml')
          .writeAsStringSync(_report([_killed('a', 'lib/src/x.dart')]));
      commitAll('base only');

      final result = await runGuard(headReport: 'missing.xml');
      expect(result.exitCode, 2, reason: '${result.stdout}\n${result.stderr}');
    });

    // A9: FR-003 translation. The scoped production file is referenced by its
    // PACKAGE URI (`package:zorphy_migrator/src/x.dart` — the `lib/` segment is
    // stripped in package URIs) from a test in a DIFFERENT package's test tree
    // (zorphy_migrator/test). The old guard grepped the root-relative needle
    // (`zorphy_migrator/lib/src/x.dart`) in zorphy/test only, so it never
    // matched and read 0 assertions on both sides — a real assertion reduction
    // (2 -> 1) slipped through as no-drop. The fix translates to the package
    // form and searches all three trees. This test fails on the unfixed script
    // (exit 0, no REGRESSION) and passes after (exit 1, REGRESSION + assertion).
    test('A9: package:-URI reference in zorphy_migrator/test is counted (translation)', () async {
      final t = Directory.systemTemp.createTempSync('zorphy_kill_set_trans_');
      try {
        void git2(List<String> args) {
          final r = Process.runSync('git', args, workingDirectory: t.path);
          expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        }

        void commit2(String message) {
          Process.runSync('git', ['add', '-A'], workingDirectory: t.path);
          final c = Process.runSync('git', [
            'commit',
            '-q',
            '-m',
            message,
          ], workingDirectory: t.path);
          expect(c.exitCode, 0, reason: '${c.stdout}${c.stderr}');
        }

        Future<ProcessResult> runTrans() => Process.run('bash', [
          '-c',
          'bash scripts/check_kill_set_non_regression.sh --base base --head head '
              '--base-report base.xml --head-report head.xml '
              '--scope mutation-scope.xml',
        ], workingDirectory: t.path);

        git2(['init', '-q']);
        git2(['config', 'user.email', 'test@example.com']);
        git2(['config', 'user.name', 'Test']);
        git2(['config', 'commit.gpgsign', 'false']);
        File('${t.path}/scripts/check_kill_set_non_regression.sh')
          ..createSync(recursive: true)
          ..writeAsStringSync(
            _read('scripts/check_kill_set_non_regression.sh'),
          );
        File('${t.path}/mutation-scope.xml').writeAsStringSync(
          '<?xml version="1.0"?><mutations><files>'
          '<file>zorphy_migrator/lib/src/x.dart</file></files></mutations>',
        );
        File('${t.path}/zorphy_migrator/lib/src/x.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync('int x() => 1;\n');

        // Kill-set test referencing the package URI (not the root-relative path).
        String killTest(int asserts) {
          final b = StringBuffer(
            "import 'package:zorphy_migrator/src/x.dart';\n",
          )..writeln('void main() {');
          for (var i = 0; i < asserts; i++) {
            b.writeln("  test('t$i', () { expect($i, $i); });");
          }
          b.writeln('}');
          return b.toString();
        }

        File('${t.path}/zorphy_migrator/test/x_test.dart')
          ..createSync(recursive: true)
          ..writeAsStringSync(killTest(2));
        commit2('base');
        git2(['branch', 'base']);
        git2(['checkout', '-q', '-b', 'head']);

        // Identical mutant totals and killed counts base->head: the only signal
        // is the FR-003 assertion drop, which the old guard could not see.
        final r = _report([_killed('a', 'zorphy_migrator/lib/src/x.dart')]);
        File('${t.path}/base.xml').writeAsStringSync(r);
        File('${t.path}/head.xml').writeAsStringSync(r);
        File('${t.path}/zorphy_migrator/test/x_test.dart')
            .writeAsStringSync(killTest(1));
        commit2('drop assertion');

        final result = await runTrans();
        final out = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 1, reason: out);
        expect(out, contains('REGRESSION'), reason: out);
        expect(out, contains('assertion'), reason: out);
      } finally {
        t.deleteSync(recursive: true);
      }
    });
  });

  group('kill-set non-regression guard (unit U1-U5)', () {
    late Directory root;

    void git(List<String> args) {
      final r = Process.runSync('git', args, workingDirectory: root.path);
      if (r.exitCode != 0) {
        fail('git ${args.join(' ')} failed: ${r.stdout}${r.stderr}');
      }
    }

    void commitAll(String message) {
      final r = Process.runSync('git', [
        'add',
        '-A',
      ], workingDirectory: root.path);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final c = Process.runSync('git', [
        'commit',
        '-q',
        '-m',
        message,
      ], workingDirectory: root.path);
      expect(c.exitCode, 0, reason: '${c.stdout}${c.stderr}');
    }

    Future<ProcessResult> runGuardRaw(List<String> scopeArgs) {
      return Process.run('bash', [
        '-c',
        'bash scripts/check_kill_set_non_regression.sh --base base --head head '
            '--base-report base.xml --head-report head.xml '
            '${scopeArgs.join(' ')}',
      ], workingDirectory: root.path);
    }

    setUp(() async {
      root = Directory.systemTemp.createTempSync('zorphy_kill_set_unit_');
      git(['init', '-q']);
      git(['config', 'user.email', 'test@example.com']);
      git(['config', 'user.name', 'Test']);
      git(['config', 'commit.gpgsign', 'false']);
      File('${root.path}/scripts/check_kill_set_non_regression.sh')
        ..createSync(recursive: true)
        ..writeAsStringSync(_read('scripts/check_kill_set_non_regression.sh'));
      File('${root.path}/mutation-scope.xml').writeAsStringSync(
        '<?xml version="1.0"?><mutations><files><file>lib/src/x.dart</file></files></mutations>',
      );
      File('${root.path}/lib/src/x.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('int x() => 1;\n');
      File('${root.path}/zorphy/test/x_test.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync(_killSetTest('lib/src/x.dart', 2));
      commitAll('base');
      git(['branch', 'base']);
      git(['checkout', '-q', '-b', 'head']);
    });

    tearDown(() => root.deleteSync(recursive: true));

    // U1: the report parser counts killed as testcases with NEITHER a <failure>
    // NOR an <error> child. A blocked (timeout/notCovered) mutant carries
    // <error> and must NOT be counted as killed. Base has 2 KILLED mutants, head
    // has 2 BLOCKED mutants (equal totals): correct counting is 2 -> 0 killed, a
    // REGRESSION. An implementation that wrongly counts <error> as killed reads
    // 2 -> 2 and would pass — so this case fails for that counting error.
    test('U1: <error> (blocked) mutants are not counted as killed', () async {
      final base = _report([
        _killed('a', 'lib/src/x.dart'),
        _killed('b', 'lib/src/x.dart'),
      ]);
      final head = _report([
        '<testcase name="a" classname="lib/src/x.dart"><error>timeout</error></testcase>',
        '<testcase name="b" classname="lib/src/x.dart"><error>notCovered</error></testcase>',
      ]);
      File('${root.path}/base.xml').writeAsStringSync(base);
      File('${root.path}/head.xml').writeAsStringSync(head);
      commitAll('killed -> blocked');

      final result = await runGuardRaw(['--scope mutation-scope.xml']);
      final out = '${result.stdout}\n${result.stderr}';
      expect(result.exitCode, 1, reason: out);
      expect(out, contains('REGRESSION'), reason: out);
      expect(out, contains('lib/src/x.dart'), reason: out);
    });

    // U2: a scoped file present in NEITHER report is skipped entirely — no
    // crash, no phantom regression (the relevance gate, not a git-diff of the
    // working tree).
    test('U2: scoped file absent from both reports is skipped', () async {
      final other = _report([
        _killed('a', 'lib/src/other.dart'),
        _survived('b', 'lib/src/other.dart'),
      ]);
      File('${root.path}/base.xml').writeAsStringSync(other);
      File('${root.path}/head.xml').writeAsStringSync(other);
      commitAll('unrelated file only');

      final result = await runGuardRaw(['--scope mutation-scope.xml']);
      final out = '${result.stdout}\n${result.stderr}';
      expect(result.exitCode, 0, reason: out);
      expect(out, isNot(contains('lib/src/x.dart')), reason: out);
    });

    // U3: the scoped set is the UNION of <file> entries across all manifests;
    // each file is judged independently and only the regressing one is named.
    test('U3: scope is the union of manifest <file> entries', () async {
      File('${root.path}/mutation-scope2.xml').writeAsStringSync(
        '<?xml version="1.0"?><mutations><files><file>lib/src/y.dart</file></files></mutations>',
      );
      File('${root.path}/lib/src/y.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('int y() => 2;\n');
      File('${root.path}/zorphy/test/y_test.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync(_killSetTest('lib/src/y.dart', 2));
      // x regresses (killed -> survivor); y is untouched (killed both sides).
      File('${root.path}/base.xml').writeAsStringSync(
        _report([
          _killed('a', 'lib/src/x.dart'),
          _killed('c', 'lib/src/y.dart'),
        ]),
      );
      File('${root.path}/head.xml').writeAsStringSync(
        _report([
          _survived('a', 'lib/src/x.dart'),
          _killed('c', 'lib/src/y.dart'),
        ]),
      );
      commitAll('two files, x regresses');

      final result = await runGuardRaw([
        '--scope mutation-scope.xml',
        '--scope mutation-scope2.xml',
      ]);
      final out = '${result.stdout}\n${result.stderr}';
      expect(result.exitCode, 1, reason: out);
      expect(out, contains('lib/src/x.dart'), reason: out);
      expect(out, isNot(contains('REGRESSION lib/src/y.dart')), reason: out);

      // Reverse case: x stays unchanged (killed both sides), only y regresses.
      // A guard that reads only the first manifest would miss y — require the
      // verdict to name it. Together the two cases catch omission of either
      // manifest.
      File('${root.path}/base.xml').writeAsStringSync(
        _report([
          _killed('a', 'lib/src/x.dart'),
          _killed('c', 'lib/src/y.dart'),
        ]),
      );
      File('${root.path}/head.xml').writeAsStringSync(
        _report([
          _killed('a', 'lib/src/x.dart'),
          _survived('c', 'lib/src/y.dart'),
        ]),
      );
      commitAll('two files, y regresses');

      final reverse = await runGuardRaw([
        '--scope mutation-scope.xml',
        '--scope mutation-scope2.xml',
      ]);
      final revOut = '${reverse.stdout}\n${reverse.stderr}';
      expect(reverse.exitCode, 1, reason: revOut);
      expect(revOut, contains('REGRESSION lib/src/y.dart'), reason: revOut);
    });

    // U4: SIMPLIFICATION requires head.total STRICTLY below base.total. An
    // unchanged total with fewer killed is a REGRESSION, never a simplification
    // (the strict-`<` boundary A4's drop case does not pin).
    test(
      'U4: equal total with fewer killed is regression, not simplification',
      () async {
        File('${root.path}/base.xml').writeAsStringSync(
          _report([
            _killed('a', 'lib/src/x.dart'),
            _killed('b', 'lib/src/x.dart'),
          ]),
        );
        File('${root.path}/head.xml').writeAsStringSync(
          _report([
            _killed('a', 'lib/src/x.dart'),
            _survived('b', 'lib/src/x.dart'),
          ]),
        );
        commitAll('equal total, one survivor');

        final result = await runGuardRaw(['--scope mutation-scope.xml']);
        final out = '${result.stdout}\n${result.stderr}';
        expect(result.exitCode, 1, reason: out);
        expect(out.toUpperCase(), isNot(contains('SIMPLIF')), reason: out);
      },
    );

    // U5: determinism — identical inputs yield byte-identical output and the
    // same exit code across runs.
    test('U5: identical inputs produce identical verdicts', () async {
      File('${root.path}/base.xml').writeAsStringSync(
        _report([
          _killed('a', 'lib/src/x.dart'),
          _killed('b', 'lib/src/x.dart'),
        ]),
      );
      File('${root.path}/head.xml').writeAsStringSync(
        _report([
          _survived('a', 'lib/src/x.dart'),
          _survived('b', 'lib/src/x.dart'),
        ]),
      );
      commitAll('regression input');

      final first = await runGuardRaw(['--scope mutation-scope.xml']);
      final second = await runGuardRaw(['--scope mutation-scope.xml']);
      expect(second.exitCode, first.exitCode);
      expect(
        '${second.stdout}\n${second.stderr}',
        '${first.stdout}\n${first.stderr}',
      );
    });
  });
}
