import 'dart:io';

import 'package:test/test.dart';

/// Cycle-log structure gate (PR #855).
///
/// The cycle logs are written by appending a `## Cycle` heading at an anchor
/// point while the body is appended somewhere else, and that silently corrupted
/// the record twice — #595 (row 63) and #597 (row 65) each landed a heading
/// whose body, RED evidence and rationale ended up inside row 60's section,
/// evicting row 60's own `r60-out` evidence (#832). `tdd_artifact_gate.sh`
/// cannot see it: it only asserts a `**RED evidence**` marker was ADDED for a
/// `lib/` change, so an empty section or a section carrying another row's
/// tokens passes it.
///
/// The check lives in `scripts/check_cycle_log_structure.sh` (a standalone,
/// testable bash script) so CI and these tests exercise the SAME code path.
/// Each case writes a synthetic `specs/<x>/tdd/cycle-log.md` and asserts the
/// script's verdict.

/// The repository root: this test runs with the `zorphy` package as cwd (the
/// documented `dart test` invocation) and the package sits directly under it.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

/// A log whose every `## Cycle` heading owns its body and whose sections carry
/// only their own row's tokens — the shape the gate must accept. A heading that
/// declares no row (`Cycle 1`) is legitimate and must not be judged.
const _wellFormed = '''
# Cycle Log — synthetic

## Cycle 1 — baseline sweep

The baseline sweep reported 12 survivors across the runtime scope.

## Cycle 5 — update_result.dart pins (row 60, PR #556)

Sweep `/tmp/r60-out` → `Undetected Mutations: 3 (10.71%)`.

## Cycle 5 — doctor_result.dart pins (row 63, PR #595)

Sweep `/tmp/r63-out` → `Undetected Mutations: 7 (24.14%)`.
''';

/// A heading followed immediately by another heading: the row records nothing,
/// which is the signature of the #595/#597 splice. The gate must reject it.
const _splicedHeading = '''
# Cycle Log — synthetic

## Cycle 5 — v3_codemod.dart equivalence removal (row 54, PR #554)
## Cycle 5 — v3_codemod.dart equivalence removal (row 54, PR #563)

The focused sweep reported 4 survivors on the first pass.
''';

/// Row 60's section carrying row 63's sweep tokens — the #832 corruption
/// itself. The gate must reject it and name the foreign row.
const _foreignRowTokens = '''
# Cycle Log — synthetic

## Cycle 5 — update_result.dart pins (row 60, PR #556)

Sweep `/tmp/r60-out` → 3 survivors, then `/tmp/r63-out` → 7 survivors.

## Cycle 5 — doctor_result.dart pins (row 63, PR #595)

Sweep `/tmp/r63-out2` → 0 survivors.
''';

/// A token naming a PR, not a row (`r814-`), inside row 66's section. No heading
/// declares row 814, so the token is not another row's evidence and must NOT be
/// reported — the gate judges rows it can see in the file, nothing else.
const _prNumberedToken = '''
# Cycle Log — synthetic

## Cycle 5 — doctor_service.dart gate (row 66, PR #603, corrected by #814)

Re-verified in `/tmp/r814-out` → `Undetected Mutations: 0 (0.00%)`.
''';

/// A `## Cycle` heading that itself carries another row's token. The heading is
/// where a section's traceability lives, so a foreign token there misroutes it
/// exactly as a body token does. The gate must report it at the heading's line
/// without counting the heading as the section's body.
const _foreignTokenInHeading = '''
# Cycle Log — synthetic

## Cycle 5 — update_result.dart pins, re-confirmed by `/tmp/r63-out` (row 60, PR #556)

Sweep `/tmp/r60-out` → 3 survivors.

## Cycle 5 — doctor_result.dart pins (row 63, PR #595)

Sweep `/tmp/r63-out` → 7 survivors.
''';

/// An artifact name that merely EMBEDS a row token (`doctor63-out`) is not row
/// 63's evidence: a token has to start on a boundary. Judging it foreign fails a
/// clean log over a name that names no row at all.
const _embeddedTokenInArtifactName = '''
# Cycle Log — synthetic

## Cycle 5 — update_result.dart pins (row 60, PR #556)

Doctor sweep wrote `/tmp/doctor63-out` → 3 survivors.

## Cycle 5 — doctor_result.dart pins (row 63, PR #595)

Sweep `/tmp/r63-out` → 7 survivors.
''';

void main() {
  group('Cycle log structure gate (PR #855)', () {
    late Directory root;
    late String gateScript;

    setUp(() {
      gateScript = '$_repoRoot/scripts/check_cycle_log_structure.sh';
      root = Directory.systemTemp.createTempSync('zorphy_cycle_log_gate_');
    });

    tearDown(() => root.deleteSync(recursive: true));

    /// Writes [content] to the default log location under [root] —
    /// `specs/<feature>/tdd/cycle-log.md`, the path the gate discovers — and
    /// returns that relative path.
    String writeLog(String content, {String feature = '440-synthetic'}) {
      final relative = 'specs/$feature/tdd/cycle-log.md';
      File('${root.path}/$relative')
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
      return relative;
    }

    /// Runs the gate in [root], either with no arguments (the CI invocation,
    /// which discovers `specs/*/tdd/cycle-log.md`) or against [path].
    ProcessResult runGate({String? path}) => Process.runSync('bash', [
      gateScript,
      ?path,
    ], workingDirectory: root.path);

    test('a well-formed log PASSES', () {
      writeLog(_wellFormed);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'every heading owns its body and no section is foreign:\n$out',
      );
      expect(out, contains('pass'));
    });

    test('a heading that owns no body FAILS, naming the line', () {
      writeLog(_splicedHeading);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: 'an empty cycle section records nothing:\n$out',
      );
      expect(
        out,
        contains('empty section'),
        reason: 'the defect must be named, not merely counted:\n$out',
      );
      expect(
        out,
        contains('cycle-log.md:3'),
        reason: 'the failing position must be reported as file:line:\n$out',
      );
    });

    test('a section carrying another row\'s tokens FAILS, naming the row', () {
      writeLog(_foreignRowTokens);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason: "row 60's section must not own row 63's evidence:\n$out",
      );
      expect(
        out,
        contains("carries row 63's evidence token"),
        reason: 'the foreign row must be named:\n$out',
      );
      expect(
        out,
        contains('cycle-log.md:5'),
        reason:
            'the foreign token is on line 5, not on row 63\'s heading:\n$out',
      );
    });

    test('a token naming a PR rather than a row is not foreign', () {
      writeLog(_prNumberedToken);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: 'r814- names PR #814, which declares no row:\n$out',
      );
    });

    test('a foreign token in a cycle heading FAILS, naming that line', () {
      writeLog(_foreignTokenInHeading);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        isNot(0),
        reason:
            "a heading carries the section's traceability, so row 60's must "
            "not name row 63's sweep:\n$out",
      );
      expect(
        out,
        contains("carries row 63's evidence token"),
        reason: 'the foreign row must be named:\n$out',
      );
      expect(
        out,
        contains('cycle-log.md:3'),
        reason: 'the token sits on the heading, which is line 3:\n$out',
      );
    });

    test('a row token embedded in an artifact name is not foreign', () {
      writeLog(_embeddedTokenInArtifactName);

      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        0,
        reason: "doctor63-out names an artifact, not row 63's evidence:\n$out",
      );
      expect(out, contains('pass'));
    });

    test('no cycle-log to check is a FAIL-CLOSED error, not a pass', () {
      final result = runGate();
      final out = '${result.stdout}\n${result.stderr}';

      expect(
        result.exitCode,
        2,
        reason:
            'a gate that cannot see its input must never report a pass:\n'
            '$out',
      );
      expect(
        out,
        contains(
          'no cycle-log.md under specs/, zorphy/specs/ or zorphy_annotation/specs/ to check',
        ),
      );
    });

    test('an explicitly named log is checked on its own', () {
      final clean = writeLog(_wellFormed);
      // A second, defective log in the same tree. Naming only the clean one
      // must pass, which is how a caller scopes the check to one spec.
      writeLog(_splicedHeading, feature: '441-synthetic');

      final named = runGate(path: clean);
      final namedOut = '${named.stdout}\n${named.stderr}';
      expect(
        named.exitCode,
        0,
        reason: 'only the named log is in scope:\n$namedOut',
      );

      final all = runGate();
      final allOut = '${all.stdout}\n${all.stderr}';
      expect(
        all.exitCode,
        isNot(0),
        reason: 'the discovery run sees the defective sibling:\n$allOut',
      );
    });
  });
}
