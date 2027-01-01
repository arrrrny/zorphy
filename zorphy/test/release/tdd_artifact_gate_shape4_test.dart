// Shape-4 self-tests for the tdd_artifact_gate (issue #1727).
//
// Relocated here from tdd_artifact_gate_test.dart so this PR's lib changes
// keep the unchanged-test lock intact: the gate treats ANY modification to an
// existing (non-required-pair) test as lock-breaking, and shape 4 — the only
// honest shape for a detection-neutral pure move — requires the lock. These
// self-tests exercise the gate with synthetic fixtures (a temp repo, a fake
// `placeholder.dart` source, a synthetic cycle-log); they are the gate's own
// tests, not evidence for the #1580 emitter move, so they belong in their own
// file and must not modify the release test file that this PR also touches.
//
// The fixtures mirror the real contract: a lock-intact, byte-exact,
// base==HEAD undetected-count neutral record passes; a broken lock, a moved
// count, a missing green summary, or a plain marker all fail.

import 'dart:io';

import 'package:test/test.dart';

/// The repository root: this test runs with the `zorphy` package as cwd and
/// the package sits directly under it.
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

/// A detection-neutral pure-move RED record (issue #1727): a byte-exact
/// reassembly that changes no behaviour. There is no failing test (the move is
/// green), no survivor drop (the base and HEAD undetected counts are EQUAL), and
/// no analyze red (clean) — shapes 1-3 cannot honestly accept it, so the gate
/// needs shape 4 for exactly this. The unchanged-test lock must hold.
const _neutralPureMoveRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from
  `zorphy/lib/src/placeholder/collections.dart` + `core.dart` against pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on HEAD
  (detection-neutral: base == HEAD undetected count, no survivor drop)
- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
  (paired tests green, unchanged-test lock intact)
''';

/// The same neutral record but with a MOVED undetected count (base 43, HEAD 0):
/// a survivor drop under the wrong marker, not neutrality. The gate must reject
/// it — shape 4 requires base==HEAD, not base>0 -> 0.
const _neutralRedCountMismatch = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 0 (0.00%)` on HEAD
- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
''';

/// The same neutral record but with the green summary missing: the paired-test
/// evidence is absent, so the record is incomplete. The gate must reject it.
const _neutralRedNoGreen = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on HEAD
- `dart test test/placeholder/placeholder_test.dart` → (green summary not recorded)
''';

/// The neutral evidence under the PLAIN marker (no parenthetical). The
/// parenthetical selects the shape, so this matches no shape and must be
/// rejected — the #993 lesson generalized to shape 4.
const _neutralRedPlainMarker = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence:**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on HEAD
- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
''';

/// The same neutral record but with TWO base measurements and NO head
/// measurement: the counts must bind to distinct base AND HEAD sides, so this
/// must be rejected (#coderabbit 5114583155).
const _neutralRedTwoBaseNoHead = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on the base
- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
''';

/// The same neutral record but whose reassembly FAILED
/// ("NOT byte-exact; pristine comparison differs") while carrying valid counts
/// and green: the reassembly must be affirmative, not keyword-matched
/// (#coderabbit 5114583162).
const _neutralRedFailedReassembly = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` from pristine
  HEAD → NOT byte-exact; pristine comparison differs (behaviour changed)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on HEAD
- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
''';

/// The shape-4 marker, reassembly, and counts sit in cycle 1 but the paired-test
/// green lives in a DIFFERENT (plain-marker) cycle: evidence is evaluated
/// inside the selected shape-4 record, never bleached from another cycle
/// (#coderabbit 5114583164).
const _neutralRedCrossCycleBleed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral pure move

**RED evidence (detection-neutral pure move):**

- reassembled `zorphy/lib/src/placeholder.dart` byte-for-byte from pristine
  HEAD → byte-identical (byte-exact reassembly vs pristine, no behaviour change)
- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 43 (4.3%)` on the base; `Undetected Mutations: 43 (4.3%)` on HEAD

## Cycle 2 — unrelated

**RED evidence:**

- `dart test test/placeholder/placeholder_test.dart` → `All tests passed!`
''';

/// A detection-neutral pure move: `zorphy/lib/src/placeholder.dart` becomes a
/// facade re-exporting the code moved into `placeholder/collections.dart` and
/// `placeholder/core.dart`, with the shape-4 cycle-log [cycleLog]. No existing
/// test is modified, so the unchanged-test lock holds.
Map<String, String> _neutralPartitionHead(String cycleLog) => {
  'zorphy/lib/src/placeholder.dart': "// facade\nexport 'placeholder/collections.dart';\nexport 'placeholder/core.dart';\n",
  'zorphy/lib/src/placeholder/collections.dart': '// original part a\n',
  'zorphy/lib/src/placeholder/core.dart': '// original part b\n',
  'specs/142-v3-0-0-refactor/tdd/cycle-log.md': cycleLog,
};

void main() {
  group('TDD artifact gate — shape 4 (detection-neutral pure move, #1727)', () {
    late Directory root;
    late String gateScript;
    setUp(() {
      gateScript = '$_repoRoot/scripts/tdd_artifact_gate.sh';
      root = Directory.systemTemp.createTempSync('zorphy_tdd_gate_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      _write(root, 'zorphy/lib/src/placeholder.dart', '// base\n');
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

    /// Runs the gate script against [base]..[head] in [root].
    ProcessResult runGate(String base, String head) => Process.runSync('bash', [
      gateScript,
      '--base',
      base,
      '--head',
      head,
    ], workingDirectory: root.path);

    test('a detection-neutral pure move with a valid neutral record PASSES '
        '(shape 4)', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralPureMoveRed),
        'refactor: partition placeholder.dart (detection-neutral pure move)',
      );

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a lock-intact, byte-exact, base==HEAD neutral-move record must '
            'pass as shape 4:\n$out',
      );
    });

    test('a detection-neutral record FAILS when the unchanged-test lock is '
        'broken', () {
      final baseCommit = commit({
        'zorphy/test/runtime/example_test.dart': '// original test\n',
      }, 'chore: seed an existing test');
      final head = commit({
        ..._neutralPartitionHead(_neutralPureMoveRed),
        'zorphy/test/runtime/example_test.dart': '// weakened test\n',
      }, 'refactor: neutral move BUT weaken an existing test');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a modified existing test must break the lock and fail shape 4:\n$out',
      );
      expect(
        out,
        contains('unchanged-test lock is BROKEN'),
        reason: 'the verdict must report the broken lock:\n$out',
      );
    });

    test('a detection-neutral record with a MOVED undetected count FAILS', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralRedCountMismatch),
        'refactor: neutral move but counts moved 43 -> 0',
      );

      final result = runGate(base, head);

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a base!=HEAD undetected count is not neutrality and must fail',
      );
    });

    test(
      'a detection-neutral record with no green paired-test summary FAILS',
      () {
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit(
          _neutralPartitionHead(_neutralRedNoGreen),
          'refactor: neutral move but green summary missing',
        );

        final result = runGate(base, head);

        expect(
          result.exitCode,
          isNot(0),
          reason: 'a neutral record without paired-test green must fail',
        );
      },
    );

    test('a neutral record under the PLAIN marker FAILS (parenthetical selects '
        'shape 4)', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralRedPlainMarker),
        'refactor: neutral evidence under a plain marker',
      );

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(result.exitCode, isNot(0), reason: out);
      expect(
        out,
        contains('detection-neutral pure move'),
        reason:
            'the verdict must name shape 4\'s parenthetical that selects it:\n$out',
      );
    });

    test('a neutral record with two base counts and NO head count FAILS '
        '(counts must bind to both sides)', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralRedTwoBaseNoHead),
        'refactor: neutral move but two base counts, no HEAD count',
      );

      final result = runGate(base, head);
      expect(
        result.exitCode,
        isNot(0),
        reason: 'a base-only count with no HEAD measurement must fail shape 4',
      );
    });

    test('a neutral record whose reassembly FAILED (not byte-exact) FAILS, '
        'though it carries the keywords', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralRedFailedReassembly),
        'refactor: neutral move but a failed reassembly recorded',
      );

      final result = runGate(base, head);
      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a "NOT byte-exact … differs" reassembly must fail shape 4 '
            'even though the keywords appear',
      );
    });

    test('a neutral record with valid evidence in one cycle and the green in '
        'another FAILS (evidence must stay in the selected record)', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        _neutralPartitionHead(_neutralRedCrossCycleBleed),
        'refactor: neutral move but the green bleeds from another cycle',
      );

      final result = runGate(base, head);
      expect(
        result.exitCode,
        isNot(0),
        reason: 'cross-cycle evidence bleed must not satisfy shape 4',
      );
    });

    test('a neutral record FAILS when a non-pair test is DELETED '
        '(the lock covers deletions, not just modifications)', () {
      final baseCommit = commit({
        'zorphy/test/runtime/example_test.dart': '// original test\n',
      }, 'chore: seed an existing non-pair test');
      // Head: the neutral partition + cycle-log, with the non-pair test
      // actually removed (git rm) so the diff shows a deletion (D).
      for (final entry in _neutralPartitionHead(_neutralPureMoveRed).entries) {
        _write(root, entry.key, entry.value);
      }
      _git(root, ['rm', '-q', 'zorphy/test/runtime/example_test.dart']);
      _git(root, ['add', '-A']);
      _git(root, [
        'commit',
        '-q',
        '-m',
        'refactor: neutral move but a non-pair test was deleted',
      ]);
      final head = _run(root, ['git', 'rev-parse', 'HEAD']);

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';
      expect(
        result.exitCode,
        isNot(0),
        reason:
            'deleting a non-pair test must break the unchanged-test lock:\n$out',
      );
      expect(
        out,
        contains('unchanged-test lock is BROKEN'),
        reason:
            'the verdict must report the broken lock after a deletion:\n$out',
      );
    });
  });
}
