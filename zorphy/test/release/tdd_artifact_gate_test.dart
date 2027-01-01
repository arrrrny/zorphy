import 'dart:io';

import 'package:test/test.dart';

/// TDD artifact merge gate (issue #392, scope A).
///
/// zorphy was ~85% TDD, not 100%: the discipline was opt-in and unaudited, so
/// the commits that mattered most — the v3 annotation/archetype surface — landed
/// test-after or test-with, with no `specs/*/tdd/cycle-log.md` RED record. This
/// gate makes the artifact mechanical: a PR that touches `zorphy/lib/**` or
/// `zorphy_annotation/lib/**` MUST carry at least one `specs/*/tdd/cycle-log.md`
/// entry added in the same PR, with a RED record (the failing command + output)
/// for each behavior it adds or changes.
///
/// The gate is deterministic and LLM-free: it diffs the PR's changed paths
/// against the cycle-log diff and fails closed — missing evidence is a gap,
/// never an assumption. Carve-outs by title prefix / label (`style:`,
/// `docs:`, `chore(release)`, `chore(deps)`) are honoured by the caller; the
/// core lib-only-without-RED case is what these tests pin.
///
/// The gate logic lives in `scripts/tdd_artifact_gate.sh` (a standalone,
/// testable bash script) so CI and this test exercise the SAME code path. These
/// tests build a throwaway git repo, commit a lib-only change with and without a
/// RED cycle-log entry, and assert the script's verdict.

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

/// A RED cycle-log entry: the minimum the gate requires — a `**RED evidence**`
/// marker plus the failing command/output it must carry.
const _redCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — a behavior

**RED evidence (commands run, outputs excerpted):**

- `dart test test/runtime/example_test.dart` → `00:00 +0 -1: Some tests failed`
''';

/// A behaviour-preserving RED record: equivalent-mutant removal proven by
/// `dart run zuraffa_mutation_test` (survivors on base, 0 on HEAD), under the
/// unchanged-test lock.
const _behaviourPreservingRed = '''
# Cycle Log — synthetic

## Cycle 1 — equivalent-mutant removal

**RED evidence (behaviour-preserving):**

- `dart run zuraffa_mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 3 (2.63%)` on the base; `0 (0.00%)` on HEAD.
''';

/// A detection-neutral RED record (issue #1725): a behaviour-preserving PURE
/// MOVE (a partition/facade split) leaves mutation detection unchanged, so the
/// honest head survivor count EQUALS the base count — never the head `0 (0.00%)`
/// shape 2 demands. The gate must accept the equal non-zero counts under the
/// explicit `(detection-neutral)` marker, under the unchanged-test lock.
const _detectionNeutralRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral partition

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 43 (23.89%)`
  → head:  `Undetected Mutations: 43 (23.89%)`
''';

/// The real PR #1723 shape: the log was written before this gate shape and marks
/// itself `(behaviour-preserving)` while its honest counts are EQUAL (43 -> 43,
/// no head `0`). The gate must accept it — a pure move attested honestly, not
/// forced into a head-zero it cannot claim.
const _behaviourPreservingEqualCounts = '''
# Cycle Log — synthetic

## Cycle 1 — behaviour-preserving partition

**RED evidence (behaviour-preserving):** — mutation sweep under the unchanged
test lock. Base and HEAD carry the same survivor count: the partition moves
code, it does not add or remove behaviour.

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 43 (23.89%)`
  → head:  `Undetected Mutations: 43 (23.89%)`
''';

/// A detection-neutral record whose counts DIFFER (43 -> 17). A decrease that is
/// neither neutral (equal) nor a shape-2 simplification (head `0`), so the gate
/// must reject it: the honest verdict for a pure move is base == head == N.
const _detectionNeutralUnequalRed = '''
# Cycle Log — synthetic

## Cycle 1 — claimed detection-neutral, but the counts differ

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 43 (23.89%)`
  → head:  `Undetected Mutations: 17 (11.11%)`
''';

/// A detection-neutral record carrying only a base count — no head side to
/// compare against. The gate must reject it: a single count is not a neutral
/// attestation.
const _detectionNeutralBaseOnlyRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral, base count only

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 43 (23.89%)`
''';

/// A detection-neutral record carrying TWO base-side counts (base-focused 43
/// and base-broad 43) and NO head side. The old shape-4 `uniq -d` check saw 43
/// twice anywhere in the record and accepted it — a fail-open with no head
/// attestation. The gate must reject it: a neutral attestation needs a base AND
/// a head side.
const _detectionNeutralTwoBaseCountsRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral partition, double base sweep, no head

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base (focused): `Undetected Mutations: 43 (23.89%)`
  → base (broad): `Undetected Mutations: 43 (23.89%)`
''';

/// A detection-neutral record carrying matching MULTI-SWEEP counts on both
/// sides (base focused 43 + broad 31, head focused 43 + broad 31). The
/// equality is on the count sets, not on a single pair, so a log with two
/// sweeps per side attests neutrality honestly.
const _detectionNeutralMultiSweepRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral partition, focused and broad sweeps

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base (focused): `Undetected Mutations: 43 (23.89%)`
  → base (broad): `Undetected Mutations: 31 (17.22%)`
  → head (focused): `Undetected Mutations: 43 (23.89%)`
  → head (broad): `Undetected Mutations: 31 (17.22%)`
''';

/// A detection-neutral record claiming zero survivors (0 -> 0). The shape requires
/// N > 0 — a zero claim is shape-2 territory and the neutral shape must not
/// accept a fabricated zero. The gate must reject it.
const _detectionNeutralZeroRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral, zero survivors claimed

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 0 (0.00%)`
  → head:  `Undetected Mutations: 0 (0.00%)`
''';

/// A detection-neutral record whose base and head counts sit on ONE line
/// (base 43, head 17 — unequal). Both side-scoped pipelines select that line
/// and extract BOTH counts into both sets, so the sets compare equal and the
/// gate accepted unequal evidence. A line carrying both side labels is
/// ambiguous: the record must be rejected fail-closed.
const _detectionNeutralMixedLineRed = '''
# Cycle Log — synthetic

## Cycle 1 — detection-neutral partition, mixed-line evidence

**RED evidence (detection-neutral):**

- `dart run zuraffa_mutation_test -f all -o .dart_tool/out .dart_tool/scope.xml`
  → base: `Undetected Mutations: 43 (23.89%)`; → head: `Undetected Mutations: 17 (11.11%)`
''';

/// The pre-rename spelling, as a historical cycle-log recorded it. The gate
/// must keep accepting it: the log is evidence of the command that ran then,
/// and rewriting history to the new name would be a lie about what was run.
const _historicalBehaviourPreservingRed = '''
# Cycle Log — synthetic

## Cycle 1 — equivalent-mutant removal

**RED evidence (behaviour-preserving):**

- `dart run mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 3 (2.63%)` on the base; `0 (0.00%)` on HEAD.
''';

/// A behaviour-preserving record whose only survivor evidence is a prose
/// mention — no base count and no HEAD `0`. The gate must reject it: a loose
/// `survivor` keyword match would have passed it.
const _proseSurvivorRed = '''
# Cycle Log — synthetic

## Cycle 1 — equivalent-mutant removal

**RED evidence (behaviour-preserving):**

- `dart run mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → no survivor remains after the refactor.
''';

/// A behaviour-preserving record with a base survivor count but NO HEAD `0`
/// line. The gate must reject it: base>0 alone is not proof the refactor killed
/// the equivalent mutant.
const _baseOnlyRed = '''
# Cycle Log — synthetic

## Cycle 1 — equivalent-mutant removal

**RED evidence (behaviour-preserving):**

- `dart run mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 3 (2.63%)` on the base.
''';

/// Behaviour-preserving evidence under the PLAIN marker. The parenthetical
/// selects the shape, so this matches neither branch — the base count and the
/// HEAD `0` are there, but no `dart test` failure exists to satisfy shape 1.
/// The gate must reject it AND say that the marker spelling is what selected
/// the shape (#993 was rejected as "no RED record was added" while carrying
/// exactly this evidence, which reads as a gate bug rather than a one-word fix).
const _mutationUnderPlainMarker = '''
# Cycle Log — synthetic

## Cycle 1 — equivalent-mutant removal

**RED evidence:**

- `dart run mutation_test -f all -o /tmp/out /tmp/scope.xml`
  → `Undetected Mutations: 3 (2.63%)` on the base; `0 (0.00%)` on HEAD.
''';

/// An analyze-based RED record (issue #1404): the GENERATED code did not
/// analyze before the fix — `dart analyze` reported a non-zero issue count —
/// and the cycle-log records that count. This is the evidence PR #1401's
/// cycle-log carries for #1399. The gate must accept it as shape 3. Root
/// `specs/` path, so this test isolates the shape-3 fix from the pathspec fix.
const _analyzeRedCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — analyze-based red

**RED evidence (before the fix):**

- generated `base_shape.zorphy.dart` called `Shape.fromTrusted(...)` on an
  abstract base; `dart analyze lib/crosslib/` (parts un-excluded) → `19 issues`
  (12 errors, 2 unused `_XCopyWith` warnings) before the fix.
''';

/// A shape-1 (test-failure) RED placed under `zorphy/specs/` — the real
/// convention (e.g. `zorphy/specs/1399-.../tdd/cycle-log.md`). The
/// shape-1 evidence isolates the PATHSPEC fix: before the pathspec fix the
/// root-anchored pathspec never sees a `zorphy/specs/` cycle-log at all, so
/// this fails for the pathspec reason alone.
const _shape1RedZorphySpecsCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — a behavior

**RED evidence (commands run, outputs excerpted):**

- `dart test test/runtime/example_test.dart` → `00:00 +0 -1: Some tests failed`
''';

/// The full PR #1401 shape: a cycle-log under `zorphy/specs/` carrying an
/// analyze-based RED. Both the pathspec fix AND the shape-3 fix are needed for
/// this to pass — the integration case.
const _analyzeRedZorphySpecsCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — analyze-based red

**RED evidence (before the fix):**

- generated `base_shape.zorphy.dart` called `Shape.fromTrusted(...)`;
  `dart analyze lib/crosslib/` (parts un-excluded) → `19 issues` before the fix.
''';

/// A RED marker plus an analyze command but a CLEAN result — no non-zero issue
/// count, no error line. The gate must REJECT this: shape 3 requires a real
/// red (a pre-fix issue count), not a clean analyze wearing a RED marker.
const _analyzeGreenCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — claims a red but analyzes clean

**RED evidence (before the fix):**

- `dart analyze lib/` → `No issues found!`
''';

/// Analyze-based RED whose count is singular ("1 issue found.") — the exact
/// form the review found rejected by the `issues`-only pattern. The count must
/// bind to the analyze command (same line) and be non-zero; the singular and
/// plural forms are both accepted, `0 issues` is not.
const _analyzeRedSingularCycleLog = '''
# Cycle Log — synthetic

## Cycle 1 — analyze-based red

**RED evidence (before the fix):**

- generated `base_shape.zorphy.dart` called `Shape.fromTrusted(...)` on an
  abstract base; `dart analyze lib/crosslib/` (parts un-excluded) → `1 issue found`
  before the fix.
''';

/// The review's exploit for the binding: a RED marker and a CLEAN analyze
/// result, plus an unrelated "3 issues" tally in a later section. Three
/// independent greps over the added lines matched all three and the gate passed
/// a log with no real red. The count must bind to the analyze command, so this
/// must FAIL.
const _cleanAnalyzeWithUnrelatedCount = '''
# Cycle Log — synthetic

## Cycle 1 — claims a red but analyzes clean

**RED evidence (before the fix):**

- `dart analyze lib/` → `No issues found!`

## Cycle 2 — housekeeping

Closed 3 issues in the tracker.
''';

void main() {
  group('TDD artifact gate (issue #392)', () {
    late Directory root;
    late String gateScript;

    setUp(() {
      gateScript = '$_repoRoot/scripts/tdd_artifact_gate.sh';
      root = Directory.systemTemp.createTempSync('zorphy_tdd_gate_');
      _git(root, ['init', '-q']);
      _git(root, ['config', 'user.email', 'test@example.com']);
      _git(root, ['config', 'user.name', 'Test']);
      // A base commit so the gate has a diff base (the PR's base).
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

    /// Runs the gate script in exact-range mode against [base]..[head].
    ProcessResult runGateExact(String base, String head) => Process.runSync(
      'bash',
      [gateScript, '--exact-base', '--base', base, '--head', head],
      workingDirectory: root.path,
    );

    test('a lib-only change with no RED cycle-log entry FAILS the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, no test\n',
      }, 'feat: change lib without a test');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a lib-only PR without a RED record must fail the gate:\n$out',
      );
      expect(
        out,
        contains('RED'),
        reason: 'the failure must name the missing RED evidence:\n$out',
      );
    });

    test('a lib-only change WITH a RED cycle-log entry PASSES the gate', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, with test\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _redCycleLog,
      }, 'feat: change lib with a RED record');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a lib-only PR carrying a RED record must pass:\n$out',
      );
    });

    test('a lib change that only moves whitespace carries no behaviour, so '
        'it is exempt', () {
      // Run 48585239818: a merge of `release/3.3.5` whose whole lib diff was one
      // blank line after an enum member turned master red, because the gate
      // asked for RED evidence for a change that adds no behaviour. Evidence is
      // for behaviour; a blank line is not behaviour.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// base\n\n',
      }, 'chore: a blank line under lib');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a blank-line-only lib diff has nothing to prove:\n$out',
      );
      expect(
        out,
        contains('only in whitespace'),
        reason: 'the pass must say it looked and found no behaviour:\n$out',
      );
    });

    test('a lib change that re-spaces a line is still a change', () {
      // The exemption stops at leading whitespace and blank lines. Intra-line
      // spacing can move a string literal's bytes, so it keeps owing a record —
      // the narrow rule, not "ignore whitespace".
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '//  base\n',
      }, 'chore: re-space a comment under lib');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'a re-spaced line is still a change and owes a record:\n$out',
      );
    });

    test('a release version bump under lib/ carries no behaviour, so it is '
        'exempt', () {
      // Run 49131151416: a push carrying the v3.8.3 release commits turned
      // master red because `publish.sh` rewrote the `packageVersion` constant
      // in `zorphy/lib/src/version.dart`. A version string is a release step,
      // not a behaviour to prove with a failing test.
      final base = commit({
        'zorphy/lib/src/version.dart':
            "const String packageVersion = '3.8.2';\n",
      }, 'chore: version constant at 3.8.2');
      final head = commit({
        'zorphy/lib/src/version.dart':
            "const String packageVersion = '3.8.3';\n",
      }, 'chore: release v3.8.3');

      final result = runGateExact(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a release version bump owes no RED record:\n$out',
      );
      expect(
        out,
        contains('release version bump'),
        reason: 'the pass must say what it exempted:\n$out',
      );
    });

    test('a version bump bundled with another lib change still owes a record', () {
      // The exemption is per-file and shape-narrow: the bump cannot smuggle an
      // unrelated behaviour change past the gate.
      final base = commit({
        'zorphy/lib/src/version.dart':
            "const String packageVersion = '3.8.2';\n",
      }, 'chore: version constant at 3.8.2');
      final head = commit({
        'zorphy/lib/src/version.dart':
            "const String packageVersion = '3.8.3';\n",
        'zorphy/lib/src/placeholder.dart': '// changed behaviour\n',
      }, 'feat: release bump plus a behaviour change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'the bundled behaviour change still owes a RED record:\n$out',
      );
    });

    test('a non-version edit to version.dart still owes a record', () {
      final base = commit({
        'zorphy/lib/src/version.dart':
            "// base\n\nconst String packageVersion = '3.8.2';\n",
      }, 'chore: version constant at 3.8.2');
      final head = commit({
        'zorphy/lib/src/version.dart':
            "// moved comment\n\nconst String packageVersion = '3.8.3';\n",
      }, 'chore: release bump plus a comment change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'only the constant value is exempt:\n$out',
      );
    });

    test('a test-only change (no lib touch) is exempt', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/test/runtime/example_test.dart': '// new test only\n',
      }, 'test: add a test, no lib change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'a PR that does not touch lib/ must pass the gate:\n$out',
      );
    });

    test('a base branch that moved under the PR does not hand it lib/ changes', () {
      // The failure that took out `feat/issue-808`: a docs-only PR was reported
      // as changing `contract_test_ast_emitter.dart`, because the gate diffed
      // `<base tip>..HEAD` — two-dot — so every lib commit master landed since
      // the branch point read as a change this PR had to justify with a RED
      // record. The gate now diffs the MERGE BASE, so mainline movement is not
      // the PR's behaviour.
      final masterBranch = _run(root, [
        'git',
        'rev-parse',
        '--abbrev-ref',
        'HEAD',
      ]);

      _git(root, ['checkout', '-q', '-b', 'pr-branch']);
      final head = commit({'README.md': '# pr\n'}, 'docs: README only');

      _git(root, ['checkout', '-q', masterBranch]);
      commit({
        'zorphy/lib/src/placeholder.dart': '// mainline change\n',
      }, 'feat: mainline lib change');
      final advancedBase = _run(root, ['git', 'rev-parse', 'HEAD']);

      final result = runGate(advancedBase, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'the gate diffs merge-base..HEAD, so a lib change only mainline made '
            'is not this PR\'s to justify:\n$out',
      );
    });

    test('exact mode gates a rollback push that merge-base would hide', () {
      // Push callers pass the push event's before..after range. When a
      // force-push rolls master back (after is an ANCESTOR of before), the
      // pushed range reverses a library change. Merge-base normalization
      // collapses before..after to after..after and passes silently;
      // --exact-base must diff the real range and demand the RED record.
      final before = commit({
        'zorphy/lib/src/placeholder.dart': '// rolled-back change\n',
      }, 'feat: lib change, later rolled back');
      final after = _run(root, ['git', 'rev-parse', 'HEAD~1']);

      final normalized = runGate(before, after);
      expect(
        normalized.exitCode,
        0,
        reason:
            'merge-base normalization collapses the rollback range to an '
            'empty diff (the bug --exact-base exists to fix):\n'
            '${normalized.stdout}\n${normalized.stderr}',
      );

      final result = runGateExact(before, after);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        1,
        reason:
            'a rollback push with no RED record must fail the gate verdict, '
            'not pass on an empty merge-base diff:\n$out',
      );
      expect(
        out,
        contains('RED'),
        reason: 'the failure must name the missing RED evidence:\n$out',
      );
    });

    test('exact mode requires an explicit base', () {
      // There is no meaningful default for an exact range: silently diffing
      // origin/master..HEAD would gate someone else's mainline movement.
      final result = Process.runSync('bash', [
        gateScript,
        '--exact-base',
      ], workingDirectory: root.path);
      final out = '${result.stdout}\n${result.stderr}';

      expect(result.exitCode, 2, reason: out);
      expect(out, contains('--exact-base requires an explicit --base'));
    });

    test('exact mode rejects an invalid head as such', () {
      // An unvalidated --head surfaced only at the diff, as the misleading
      // "(invalid base ref?)" message even though the BASE was fine.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final result = runGateExact(base, 'not-a-commit');
      final out = '${result.stdout}\n${result.stderr}';

      expect(result.exitCode, 2, reason: out);
      expect(out, contains("'not-a-commit' is not a valid commit"));
    });

    test('a RED entry that is not added in the same PR does not count', () {
      // The cycle-log entry exists at base, but the PR only touches lib — the
      // entry must be ADDED in the same PR, not merely present in the tree.
      final baseCommit = commit({
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _redCycleLog,
      }, 'chore: seed a cycle log at base');
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, log is from base\n',
      }, 'feat: lib change reusing an old log');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a RED entry not added in the same PR must not satisfy the '
            'gate:\n$out',
      );
    });

    test('a deletions-only edited cycle-log does not abort the gate', () {
      // A PR that tidies an unrelated spec's cycle-log (deletions only) has no
      // `+` line for the gate to grep in that log's diff. `grep` then exits 1,
      // and under `set -euo pipefail` that aborted the whole script before it
      // ever read the log carrying the RED record — a silent exit 1 with no
      // verdict at all (the failure seen on PRs #606, #604 and #609). An empty
      // added record is a log to skip, never an abort.
      final baseCommit = commit({
        'specs/440-all-file-mutation-coverage/tdd/cycle-log.md':
            '${_redCycleLog}stale line\n',
      }, 'chore: seed an unrelated cycle log');
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed\n',
        'specs/607-union-leaf-constructor-defaults/tdd/cycle-log.md':
            _redCycleLog,
        // Sorts before spec 607, so the deletions-only log is read first.
        'specs/440-all-file-mutation-coverage/tdd/cycle-log.md': _redCycleLog,
      }, 'feat: lib change with a RED record plus a deletions-only log edit');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a deletions-only edit to an unrelated cycle-log must not abort '
            'the gate before it reads the RED record:\n$out',
      );
    });

    test('a behaviour-preserving RED passes under the unchanged-test lock', () {
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified, no test touched\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
      }, 'refactor: remove equivalent mutant, no test change');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a behaviour-preserving RED with no modified test must pass:\n$out',
      );
    });

    test(
      'a historical RED recorded with the pre-rename command still passes',
      () {
        // The dependency swap renamed the executable, not the logs that already
        // exist: a cycle-log entry recording `dart run mutation_test` is honest
        // evidence of what ran before the rename, so the gate accepts both.
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/lib/src/placeholder.dart': '// simplified, no test touched\n',
          'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
              _historicalBehaviourPreservingRed,
        }, 'refactor: remove equivalent mutant, historical command spelling');

        final result = runGate(base, head);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          0,
          reason:
              'a pre-rename RED record must keep matching (historical logs are '
              'not rewritten):\n$out',
        );
      },
    );

    test('mutation_test evidence under the plain marker FAILS, and the verdict '
        'names the marker that selects the shape', () {
      // #993: the record carried base survivors AND the HEAD `0 (0.00%)`, and
      // the gate reported "no RED record was added" because shape 2 requires the
      // `(behaviour-preserving)` parenthetical. The verdict must teach that,
      // instead of reporting an honest record as absent.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified, no test touched\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _mutationUnderPlainMarker,
      }, 'refactor: equivalent-mutant removal, unparenthesised marker');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(result.exitCode, isNot(0), reason: out);
      expect(
        out,
        contains('parenthetical SELECTS the shape'),
        reason:
            'the verdict must explain that the marker spelling selects the '
            'shape, not report the record as missing:\n$out',
      );
      expect(
        out,
        contains('behaviour-preserving'),
        reason: 'the verdict must name the marker shape 2 requires:\n$out',
      );
      expect(
        out,
        contains('unchanged-test lock holds'),
        reason:
            'the verdict must report the lock state that gates shape 2:\n$out',
      );
    });

    test('a behaviour-preserving RED FAILS when an existing test is modified', () {
      // Seed an existing test at base, then modify it in the PR: the lock must
      // reject the behaviour-preserving RED (a real behaviour change could hide
      // behind it).
      final baseCommit = commit({
        'zorphy/test/runtime/example_test.dart': '// original test\n',
      }, 'chore: seed an existing test');
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified\n',
        'zorphy/test/runtime/example_test.dart': '// weakened test\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
      }, 'refactor: change lib AND modify an existing test');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a modified existing test must break the unchanged-test lock and '
            'fail the behaviour-preserving RED:\n$out',
      );
      expect(out, contains('unchanged-test lock is BROKEN'));
    });

    test('a behaviour-preserving RED passes when only the changed source pair moves', () {
      // AGENTS.md rule 9 requires the changed source's mirrored asserting test
      // to move with it, so that one test file is the PR's OWN evidence
      // surface. The lock exists to stop a PR weakening someone else's suite,
      // not to forbid the pair update the constitution demands — the mutation
      // oracle still proves the pair kills every mutant.
      final baseCommit = commit({
        'zorphy/test/placeholder_test.dart': '// original pair\n',
      }, 'chore: seed the placeholder pair');
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified\n',
        'zorphy/test/placeholder_test.dart': '// updated pair\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
      }, 'refactor: remove equivalent mutant and update its pair');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'the changed source\'s own paired test must not break the '
            'unchanged-test lock:\n$out',
      );
    });

    test('a matched pair survives a pair list larger than a pipe buffer', () {
      // #1267: the lock read was `printf … | grep -Fxq` under `pipefail`. When
      // the pair MATCHES, `grep -q` exits at the first match, the writer takes
      // SIGPIPE, and `pipefail` reports the pipeline as failed — a MATCHED
      // pair read as a broken lock. That race turned the pair test above red
      // once under host load and green on the identical rerun.
      //
      // The race is load-dependent because a real grep may drain the whole
      // list into its buffer before scanning it. The shim below keeps grep's
      // observable contract for this read (`-q` stops at the first match, and
      // the first line IS the match) while the pair list is far larger than a
      // pipe buffer, so the unread remainder is exactly what the writer blocks
      // on: under the pipeline form, printf can never finish its write.
      // Pad the file NAME, not the directory depth: macOS caps a path at
      // MAXPATHLEN = 1024, so a deeply nested fixture dies in _write before
      // the gate ever runs (NAME_MAX = 255 leaves plenty of room in the name).
      const longSegment = 'a-very-long-directory-name-that-pads-the-pair-list';
      final paddedName = List.filled(3, longSegment).join('-');
      final head = <String, String>{
        // Sorts first, so its pair is the first line of the pair list.
        'zorphy/lib/src/aaa.dart': '// simplified\n',
        'zorphy/test/aaa_test.dart': '// updated pair\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
      };
      for (var i = 0; i < 300; i++) {
        head['zorphy/lib/src/bulk/file_${paddedName}_$i.dart'] = '// $i\n';
      }
      final baseCommit = commit({
        'zorphy/test/aaa_test.dart': '// original pair\n',
      }, 'chore: seed the pair that sorts first');
      final headCommit = commit(
        head,
        'refactor: update the pair among many lib changes',
      );

      final realGrep = _run(root, ['bash', '-c', 'command -v grep']);
      _write(root, '.shim/grep', '''
#!/usr/bin/env bash
# grep -q exits at the first match without draining stdin: read only the first
# line (the pair list's first line IS the match) so the writer still blocks on
# the unread remainder, and compare it to the pattern so a shim call that no
# longer matches the pair is caught instead of passing on the flags alone.
if [[ "\$1" == -* && "\$1" == *F* && "\$1" == *x* && "\$1" == *q* ]]; then
  IFS= read -r first
  [ "\$first" = "\$3" ] && exit 0
  exit 1
fi
exec "$realGrep" "\$@"
''');
      _run(root, ['chmod', '+x', '.shim/grep']);

      final result = Process.runSync(
        'bash',
        [gateScript, '--base', baseCommit, '--head', headCommit],
        workingDirectory: root.path,
        environment: {
          'PATH': '${root.path}/.shim:${Platform.environment['PATH']}',
        },
      );
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'the changed source\'s own pair must stay matched however large '
            'the pair list is (a printf|grep -q pipeline reads it as broken '
            'under pipefail):\n$out',
      );
    });

    test(
      'a behaviour-preserving RED passes when the pair lives in test/runtime',
      () {
        // Not every source's asserting test sits under the mirror path. A
        // source under `lib/src/cli/models/` mirrors to
        // `test/cli/models/<stem>_test.dart`, but several of those tests were
        // never relocated: they live flat in `test/runtime/` and
        // `test/release/tdd_backfill_completeness_test.dart` registers them by
        // issue. Requiring only the mirror path left the behaviour-preserving
        // RED path unreachable for every such source, so the pair allowance
        // covers both homes.
        final baseCommit = commit({
          'zorphy/test/runtime/entity_config_test.dart': '// original pair\n',
        }, 'chore: seed a legacy-located pair');
        final head = commit({
          'zorphy/lib/src/cli/models/entity_config.dart': '// simplified\n',
          'zorphy/test/runtime/entity_config_test.dart': '// updated pair\n',
          'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
        }, 'refactor: remove an equivalent mutant and move its legacy pair');

        final result = runGate(baseCommit, head);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          0,
          reason:
              'a pair that predates the mirror layout must still count as the '
              'changed source\'s own test:\n$out',
        );
      },
    );

    test(
      'a behaviour-preserving RED still FAILS when a non-pair test is modified',
      () {
        // The pair allowance must stay narrow: a PR that also edits a test
        // outside the changed source's pair can still hide a real behaviour
        // change behind the behaviour-preserving RED.
        final baseCommit = commit({
          'zorphy/test/placeholder_test.dart': '// original pair\n',
          'zorphy/test/runtime/example_test.dart': '// original test\n',
        }, 'chore: seed the pair and an unrelated test');
        final head = commit({
          'zorphy/lib/src/placeholder.dart': '// simplified\n',
          'zorphy/test/placeholder_test.dart': '// updated pair\n',
          'zorphy/test/runtime/example_test.dart': '// weakened test\n',
          'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _behaviourPreservingRed,
        }, 'refactor: update the pair AND weaken an unrelated test');

        final result = runGate(baseCommit, head);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          isNot(0),
          reason:
              'a modified test outside the changed pair must still break the '
              'unchanged-test lock:\n$out',
        );
      },
    );

    test('a behaviour-preserving RED with prose-only survivor evidence FAILS', () {
      // The survivor evidence is a prose mention ("no survivor remains") with no
      // base count and no HEAD `0`: the tightened regex must reject it, where a
      // loose `survivor` keyword alternative would have passed.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _proseSurvivorRed,
      }, 'refactor: prose-only survivor claim');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a prose-only survivor claim (no base count, no HEAD 0) must fail '
            'the behaviour-preserving RED:\n$out',
      );
    });

    test('a behaviour-preserving RED with a base count but no HEAD 0 FAILS', () {
      // A base survivor count with no HEAD `0` line: base>0 alone does not
      // prove the refactor killed the equivalent mutant, so the gate must fail.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// simplified\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _baseOnlyRed,
      }, 'refactor: base-only survivor count');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a base-only survivor count (no HEAD 0) must fail the '
            'behaviour-preserving RED:\n$out',
      );
    });

    test('a lib change with a shape-1 RED cycle-log under zorphy/specs/ PASSES', () {
      // Isolates the PATHSPEC fix (#1404): the cycle-log sits at the real
      // `zorphy/specs/<feature>/tdd/cycle-log.md` convention with a shape-1
      // (test-failure) red, so only the pathspec can gate this. Before the
      // pathspec fix the root-anchored pathspec never sees it and the gate
      // fails; after, it is found and the shape-1 red satisfies it.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, with test\n',
        'zorphy/specs/999-pathspec-isolation/tdd/cycle-log.md':
            _shape1RedZorphySpecsCycleLog,
      }, 'feat: lib change with a zorphy/specs cycle-log');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a cycle-log under zorphy/specs/ must be recognized (root-anchored '
            'pathspec bug):\n$out',
      );
    });

    test('a lib change with an analyze-based RED cycle-log at root specs/ PASSES', () {
      // Isolates the SHAPE-3 fix (#1404): root `specs/` path (pathspec already
      // works), but the RED is analyze-based, which shapes 1/2 do not accept.
      // Before the shape-3 fix the gate fails; after, it accepts the analyze
      // red (a non-zero `dart analyze` issue count is a real red: the generated
      // code did not compile).
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, analyze red\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _analyzeRedCycleLog,
      }, 'feat: lib change with an analyze-based RED');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'an analyze-based RED (non-zero dart analyze issue count) must be '
            'accepted as a RED record:\n$out',
      );
    });

    test('a lib change with an analyze-based RED under zorphy/specs/ PASSES (PR #1401 shape)', () {
      // Integration: the real PR #1401 shape — a cycle-log under
      // `zorphy/specs/` carrying an analyze-based RED. Needs BOTH the pathspec
      // fix and the shape-3 fix. Before either, the gate fails.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, analyze red\n',
        'zorphy/specs/1399-crosslib-abstract-base/tdd/cycle-log.md':
            _analyzeRedZorphySpecsCycleLog,
      }, 'feat: lib change with a zorphy/specs analyze-based RED');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a zorphy/specs cycle-log with an analyze-based RED must pass '
            '(the PR #1401 case):\n$out',
      );
    });

    test('an analyze-based RED with a clean (green) analyze result FAILS', () {
      // Precision guard for shape 3: a RED marker plus `dart analyze` but a
      // CLEAN result (`No issues found!`, no non-zero count) is not a red. The
      // gate must reject it rather than accept any log mentioning analyze.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _analyzeGreenCycleLog,
      }, 'feat: lib change with a green analyze logged as RED');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a RED marker with a clean analyze result (no non-zero issue count) '
            'must NOT satisfy the gate:\n$out',
      );
    });

    test(
      'a cycle-log outside the recognized locations does not satisfy the gate',
      () {
        // Precision guard for the pathspec fix: the fix adds the zorphy/specs/
        // and zorphy_annotation/specs/ prefixes but must NOT accept arbitrary
        // cycle-log paths (e.g. docs/…/tdd/cycle-log.md). A shape-1 red in a
        // non-cycle-log location must still fail.
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/lib/src/placeholder.dart': '// changed, with test\n',
          'docs/999-not-a-cycle-log/tdd/cycle-log.md':
              _shape1RedZorphySpecsCycleLog,
        }, 'feat: lib change with a cycle-log at a non-recognized path');

        final result = runGate(base, head);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          isNot(0),
          reason:
              'a cycle-log outside specs/, zorphy/specs/ and '
              'zorphy_annotation/specs/ must not satisfy the gate:\n$out',
        );
      },
    );

    test('an analyze-based RED with a singular issue count PASSES', () {
      // Regression for the review: the count expression accepted `issues` but
      // not `issue`, so a genuine "1 issue found." red was rejected. The gate
      // must accept it (the count still binds to the analyze command and is
      // non-zero; the plural is not required).
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, analyze red\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _analyzeRedSingularCycleLog,
      }, 'feat: lib change with an analyze-based RED, singular count');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a non-zero analyze count in the singular form ("1 issue found.") '
            'must be accepted as RED evidence:\n$out',
      );
    });

    test('a clean analyze plus an unrelated count elsewhere FAILS (count must bind)', () {
      // Regression for the review: three independent greps let a clean analyze
      // pass on an unrelated count later in the log ("Closed 3 issues"). The
      // count must bind to the analyze command, so this must still fail.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, with test\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _cleanAnalyzeWithUnrelatedCount,
      }, 'feat: clean analyze with an unrelated count elsewhere');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a clean analyze must not pass on an unrelated issue count later '
            'in the log — the count must bind to the analyze command:\n$out',
      );
    });

    test('a lib change with a shape-1 RED cycle-log under zorphy_annotation/specs/ PASSES', () {
      // Nitpick from the review: the pathspec fix added the
      // zorphy_annotation/specs/ prefix but no test covered it. This is the
      // zorphy/specs shape-1 case relocated to the annotation package, so it
      // pins that prefix the same way.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart': '// changed, with test\n',
        'zorphy_annotation/specs/999-annotation-pathspec/tdd/cycle-log.md':
            _shape1RedZorphySpecsCycleLog,
      }, 'feat: lib change with a zorphy_annotation/specs cycle-log');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a cycle-log under zorphy_annotation/specs/ must be recognized:\n$out',
      );
    });

    test('a detection-neutral RED (pure move, base==head survivors) PASSES the gate', () {
      // Issue #1725: a behaviour-preserving PURE MOVE leaves mutation detection
      // unchanged, so its honest head count EQUALS the base (43 -> 43) and can
      // never carry the head `0 (0.00%)` shape 2 demands. The new
      // `(detection-neutral)` shape must accept the equal non-zero counts.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _detectionNeutralRed,
      }, 'refactor: partition a file, detection-neutral');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a detection-neutral RED (base==head survivors) must pass the gate '
            'instead of being forced into an impossible head-zero:\n$out',
      );
    });

    test('a behaviour-preserving record with equal counts and no head 0 PASSES '
        '(PR #1723 shape)', () {
      // The real PR #1723 log carries the OLD `(behaviour-preserving)` marker
      // with equal counts (43 -> 43) and no head `0`. The gate must accept it so
      // the real pure-move PR is not blocked again.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _behaviourPreservingEqualCounts,
      }, 'refactor: partition a file, old marker equal counts');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a behaviour-preserving record with equal counts and no head 0 '
            '(the PR #1723 shape) must pass:\n$out',
      );
    });

    test('a detection-neutral record with UNEQUAL counts FAILS', () {
      // 43 -> 17 is neither neutral (equal) nor a shape-2 simplification (head
      // 0), so it must not pass: the honest verdict for a pure move is
      // base == head == N.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _detectionNeutralUnequalRed,
      }, 'refactor: partition, claimed neutral but counts differ');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a detection-neutral record with UNEQUAL base/head counts must fail '
            'the gate:\n$out',
      );
    });

    test('a detection-neutral record with a single base count FAILS', () {
      // No head side to compare against: a single count is not a neutral
      // attestation.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _detectionNeutralBaseOnlyRed,
      }, 'refactor: partition, neutral record with base count only');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a detection-neutral record with only a base count (no head side) '
            'must fail the gate:\n$out',
      );
    });

    test('a detection-neutral record with two base counts and no head FAILS', () {
      // The old shape-4 check accepted ANY duplicated count, so a log with two
      // base-side 43 counts and no head line passed — a fail-open with no head
      // attestation. The gate must require the equal N on a base AND a head side.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit(
        {
          'zorphy/lib/src/placeholder.dart':
              '// partitioned into parts, pure move\n',
          'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
              _detectionNeutralTwoBaseCountsRed,
        },
        'refactor: partition, neutral record with two base counts and no head',
      );

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a detection-neutral record with two base counts and no head side '
            'must fail the gate — a neutral attestation needs a base AND a head '
            'side:\n$out',
      );
    });

    test('a detection-neutral record with a mixed base+head line and UNEQUAL '
        'counts FAILS', () {
      // One line carrying BOTH side labels (base 43, head 17): each side
      // pipeline selects the line and extracts both counts, so the sets
      // compare equal and the gate would accept unequal evidence. A mixed
      // line is ambiguous — the record must be rejected fail-closed.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _detectionNeutralMixedLineRed,
      }, 'refactor: partition, neutral record with a mixed base+head line');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a detection-neutral record with a mixed base+head line and UNEQUAL '
            'counts must fail the gate:\n$out',
      );
    });

    test('a base-only neutral record in an earlier log does not abort the '
        'gate before a later valid RED log', () {
      // The first changed log carries base-only detection-neutral evidence
      // (no head side): the head count pipeline finds no match and, under
      // set -euo pipefail, the assignment aborts the gate with no verdict —
      // the later log's valid shape-1 RED is never checked. A no-match must
      // yield empty evidence, and the gate must keep checking later logs.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
            _detectionNeutralBaseOnlyRed,
        'zorphy/specs/1399-x/tdd/cycle-log.md': _shape1RedZorphySpecsCycleLog,
      }, 'refactor: partition, base-only neutral log plus a valid RED log');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason:
            'a base-only neutral record in an earlier log must not abort the '
            'gate — the later log carries a valid shape-1 RED and must pass:\n$out',
      );
    });

    test(
      'a detection-neutral record with matching multi-sweep counts PASSES',
      () {
        // Both sides carry focused 43 + broad 31: the count sets are equal, so
        // the neutrality attestation holds even though there is no single
        // base/head pair. The set comparison must not false-negative this.
        final base = _run(root, ['git', 'rev-parse', 'HEAD']);
        final head = commit({
          'zorphy/lib/src/placeholder.dart':
              '// partitioned into parts, pure move\n',
          'specs/142-v3-0-0-refactor/tdd/cycle-log.md':
              _detectionNeutralMultiSweepRed,
        }, 'refactor: partition, neutral record with multi-sweep counts');

        final result = runGate(base, head);
        final out = '${result.stdout}\n${result.stderr}';

        expect(
          result.exitCode,
          0,
          reason:
              'a detection-neutral record with matching counts on both sides '
              '(focused 43 + broad 31) must pass:\n$out',
        );
      },
    );

    test('a detection-neutral record claiming zero survivors FAILS', () {
      // N must be > 0: a fabricated 0 -> 0 is shape-2 territory, not a neutral
      // attestation, and the neutral shape must not accept a zero.
      final base = _run(root, ['git', 'rev-parse', 'HEAD']);
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _detectionNeutralZeroRed,
      }, 'refactor: partition, neutral record claiming zero survivors');

      final result = runGate(base, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a detection-neutral record claiming zero survivors (0 -> 0) must '
            'fail the gate — the neutral shape requires N > 0:\n$out',
      );
    });

    test('a detection-neutral record FAILS when an existing test is modified '
        '(unchanged-test lock)', () {
      // Shape 4 is lock-gated like shape 2: a modified existing test (outside
      // the changed source's own pair) breaks the lock, so the neutral record
      // cannot smuggle a behaviour change past the sweep.
      final baseCommit = commit({
        'zorphy/test/runtime/example_test.dart': '// original test\n',
      }, 'chore: seed an existing test');
      final head = commit({
        'zorphy/lib/src/placeholder.dart':
            '// partitioned into parts, pure move\n',
        'zorphy/test/runtime/example_test.dart': '// weakened test\n',
        'specs/142-v3-0-0-refactor/tdd/cycle-log.md': _detectionNeutralRed,
      }, 'refactor: partition a file AND modify an existing test');

      final result = runGate(baseCommit, head);
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            'a modified existing test must break the unchanged-test lock and '
            'fail the detection-neutral RED:\n$out',
      );
      expect(out, contains('unchanged-test lock is BROKEN'));
    });
  });
}
