// The coverage floor is a ratchet, not a slogan.
//
// `coverage-floor.txt` holds the one number CI holds this package's own `lib/`
// to — `bash scripts/check_coverage.sh` (the adapter reads this file's number
// per package; the workflow must NOT pass `--min`, which would override every
// package's floor with one number), where the gate itself is `zuraffa_ci`'s
// `zci coverage` (one published implementation, a one-line adapter per repository). This fleet's mutation
// backlog already lives by the same rule, so it is stated once here and
// enforced in every repository that carries a floor:
//
//   **a floor never goes down, and it only ever moves up toward 100.**
//
// Raising the floor is a one-line commit: `coverage-floor.txt` and
// [recordedFloor] move together. Lowering it fails this test. "The branch would
// otherwise be red" is not a reason to lower a floor — if a change really did
// remove coverage, the fix is the missing test.
//
// Two more things are asserted, because a floor is worth exactly what its
// wiring is worth: some workflow actually runs the gate against the committed
// floor (a number nothing checks is a comment with a decimal point), and the
// adapter stays an adapter (a shim that formats its own report has forked the
// engine it was supposed to share).
//
// The gate's own behaviour is covered by `zuraffa_ci`'s suite; this test only
// judges this repository's committed half of the contract.
import 'dart:io';

import 'package:test/test.dart';

/// The highest floor this repository has ever committed.
///
/// Move it up in the same commit that raises `coverage-floor.txt`. It never
/// decreases — that is the whole ratchet.
const double recordedFloor = 98.0;

/// The floor the gate is handed, as committed.
double committedFloor() {
  final file = File('coverage-floor.txt');
  expect(
    file.existsSync(),
    isTrue,
    reason:
        'coverage-floor.txt is the floor CI reads. Without it the gate either '
        'runs at its default (100%) or is not wired at all — neither is a '
        'committed floor.',
  );
  final lines = file
      .readAsLinesSync()
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  expect(
    lines,
    hasLength(1),
    reason:
        'coverage-floor.txt is ONE line: the percentage the adapter reads and '
        'hands to `zci coverage --min` for this package. Found $lines.',
  );
  final floor = double.tryParse(lines.single);
  expect(
    floor,
    isNotNull,
    reason:
        '"${lines.single}" is not a number, so the adapter would pass a '
        'usage error (exit 2) to `zci coverage` rather than a floor.',
  );
  return floor!;
}

/// This repository's root: the nearest ancestor carrying `.github/workflows`.
///
/// `dart test` runs with the package as the working directory, which is the
/// repository root for a single-package repo and one level below it in a
/// monorepo. Walking up keeps this test's text identical everywhere.
Directory repositoryRoot() {
  var directory = Directory.current;
  for (var depth = 0; depth < 4; depth++) {
    if (Directory('${directory.path}/.github/workflows').existsSync()) {
      return directory;
    }
    final parent = directory.parent;
    if (parent.path == directory.path) break;
    directory = parent;
  }
  fail('no .github/workflows above ${Directory.current.path}');
}

/// Every workflow file's text, by path.
Map<String, String> workflows() {
  final directory = Directory('${repositoryRoot().path}/.github/workflows');
  final sources = <String, String>{};
  for (final entity in directory.listSync()) {
    if (entity is! File) continue;
    if (!entity.path.endsWith('.yml') && !entity.path.endsWith('.yaml')) {
      continue;
    }
    sources[entity.path] = entity.readAsStringSync();
  }
  return sources;
}

/// [source] with its YAML comment lines removed.
///
/// Judging code, not prose: the mutation gate in this fleet learned the same
/// lesson (#399) — a manifest named in a comment is not a sweep. A workflow
/// that merely MENTIONS the gate is not running it.
String withoutComments(String source) => source
    .split('\n')
    .where((line) => !line.trimLeft().startsWith('#'))
    .join('\n');

/// The commands that invoke `scripts/check_coverage.sh` in [source], each
/// folded across backslash continuations into one logical command.
///
/// Only the invocation is judged: a `--min` on the adapter's own command
/// overrides every package's floor with one number, while a `--min` elsewhere
/// in a workflow must not trip this check. Continuations matter — the flag can
/// sit on the line after a `\`, so one physical line is not one command.
List<String> coverageAdapterCommands(String source) {
  final lines = source.split('\n');
  final commands = <String>[];
  for (var i = 0; i < lines.length; i++) {
    if (!withoutComments(lines[i]).contains('scripts/check_coverage.sh')) {
      continue;
    }
    var start = i;
    while (start > 0 &&
        withoutComments(lines[start - 1]).trimRight().endsWith('\\')) {
      start--;
    }
    var end = i;
    while (end + 1 < lines.length &&
        withoutComments(lines[end]).trimRight().endsWith('\\')) {
      end++;
    }
    commands.add(lines.sublist(start, end + 1).map(withoutComments).join(' '));
  }
  return commands;
}

void main() {
  test('coverage-floor.txt parses: one line, one number, 0..100', () {
    final floor = committedFloor();
    expect(
      floor,
      greaterThanOrEqualTo(0),
      reason: 'a negative floor is not a floor.',
    );
    expect(
      floor,
      lessThanOrEqualTo(100),
      reason:
          '100 is the destination this floor moves toward, never past it: '
          '$floor is not a line-coverage percentage.',
    );
  });

  test('the floor never goes down', () {
    final floor = committedFloor();
    expect(
      floor,
      greaterThanOrEqualTo(recordedFloor),
      reason:
          'A floor never goes down. coverage-floor.txt reads $floor but the '
          'highest floor recorded here is $recordedFloor: a lowered floor buys '
          'a green run by measuring less, which is the one thing this ratchet '
          'exists to stop. If a change really did remove coverage, the fix is '
          'the missing test — and raising a floor moves BOTH '
          'coverage-floor.txt and recordedFloor in the same commit.',
    );
  });

  test('a floor nothing checks is a slogan: a workflow runs the gate', () {
    final wired = <String>[];
    for (final source in workflows().values) {
      final code = withoutComments(source);
      if (code.contains('scripts/check_coverage.sh')) {
        wired.add(source);
      }
    }
    expect(
      wired,
      isNotEmpty,
      reason:
          'No workflow runs `scripts/check_coverage.sh`. The shim is the adapter '
          'and each package carries its own floor in `coverage-floor.txt`, but a '
          'gate no job runs enforces nothing: wire the step into the cheapest job '
          'that already resolves dependencies and runs the suite. The adapter '
          "reads each package's floor itself — the workflow must not pass "
          "`--min`, which would override every package's floor with one number.",
    );
    final overriding = <String>[];
    for (final command in coverageAdapterCommands(wired.join('\n'))) {
      if (command.contains('--min')) {
        overriding.add(command);
      }
    }
    expect(
      overriding,
      isEmpty,
      reason:
          'A wired workflow invokes `scripts/check_coverage.sh` with `--min`, '
          'which overrides EVERY package\'s floor with one number — the bug '
          'this wiring must not reintroduce. The adapter must be invoked bare '
          'and read each package\'s own `coverage-floor.txt`. Found: '
          '$overriding',
    );
  });

  test('the adapter is an adapter: it hands off, it does not fork', () {
    final shim = File('${repositoryRoot().path}/scripts/check_coverage.sh');
    expect(
      shim.existsSync(),
      isTrue,
      reason:
          'scripts/check_coverage.sh is the one-line adapter over the shared '
          'engine. Without it each repository grows its own coverage script '
          'again — the ~120 lines `zuraffa_ci` replaced.',
    );
    final source = shim.readAsStringSync();
    expect(
      source,
      contains('zuraffa_ci'),
      reason:
          'the shim must name the engine it adapts; a shim that never says '
          '`zuraffa_ci` is a copy somebody will edit in place.',
    );
    expect(
      source,
      isNot(contains('format_coverage')),
      reason:
          'the shim formats nothing itself. Collecting coverage, closing the '
          'completeness hole, measuring only this package\'s lib/ and naming '
          'every uncovered line are `zci coverage`\'s job; a shim that '
          're-implements any of it is the fork the fleet rule forbids.',
    );
  });
}
