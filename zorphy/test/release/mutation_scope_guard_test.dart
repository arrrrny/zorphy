import 'dart:io';

import 'package:test/test.dart';

/// Fast mutation scope guard (issue #392, scope C).
///
/// The mutation scope is `test/runtime/` — it MUST have ZERO process spawns
/// and pass deterministically, so a mutation sweep (hundreds of mutants × a test
/// run each) is tractable. The spawn count is a hard `== 0` gate; the wall
/// budget (`_wallBudget`) is enforced only under CI, with a generous margin, so
/// the assertion is on the bounded scope and never on a developer's host load
/// (Hard Rule 4: deterministic CI assertions only — the wall gate is confined
/// to CI for exactly that reason). Process-spawning tests (`dart compile exe`,
/// `build_runner`, `Process.run`) are mutation-intractable and belong to the
/// proof layer (`test/emission/`, `test/generation/`, `test/release/`, AOT
/// golden), which is excluded from mutation by declared scope and reported,
/// never hidden.

/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory(
  '${Directory.current.path}/..',
).resolveSymbolicLinksSync();

/// Tokens that indicate a process spawn in a Dart test.
const _spawnTokens = <String>[
  'Process.run',
  'Process.start',
  'Process.runSync',
  'dart compile',
  'build_runner',
];

/// Wall budget for `dart test test/runtime/` under CI (issue #395 AC2). The
/// measured runtime is ~15 s (605 tests, zero spawns); 90 s is a 6× margin
/// sized to absorb full-suite concurrency — under the merge gate's whole-suite
/// `dart test` run (default concurrency), the inner `dart test test/runtime`
/// subprocess competes for CPU with sibling test files, so the wall measurement
/// is taken under scheduler load, not in isolation. The margin is deliberately
/// generous so the assertion stays on the bounded scope (spawn-free, fast)
/// without admitting a slow, mutation-intractable scope, and without flaking on
/// host contention (Hard Rule 4). Enforced only when the `CI` environment
/// variable is set.
const _wallBudget = Duration(seconds: 90);

void main() {
  group('fast mutation scope (issue #392)', () {
    test('test/runtime/ has zero process-spawning files', () {
      final runtimeDir = Directory('$_repoRoot/zorphy/test/runtime');
      expect(
        runtimeDir.existsSync(),
        isTrue,
        reason: 'test/runtime/ must exist as the mutation scope',
      );

      final spawnFiles = <String>[];
      for (final file in runtimeDir.listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final content = file.readAsStringSync();
        if (_spawnTokens.any(content.contains)) {
          spawnFiles.add(file.path.replaceFirst('$_repoRoot/', ''));
        }
      }

      expect(
        spawnFiles.length,
        equals(0),
        reason:
            'the fast mutation scope (test/runtime/) must have zero '
            'process-spawning files. Move process-spawning tests to the proof '
            'layer (test/emission/, test/generation/, or test/release/):\n'
            '${spawnFiles.join('\n')}',
      );
    });

    test('dart test test/runtime/ passes (exit code) and stays inside the wall '
        'budget (CI only)', () {
      final stopwatch = Stopwatch()..start();
      final result = Process.runSync(Platform.resolvedExecutable, [
        'test',
        'test/runtime',
      ], workingDirectory: '$_repoRoot/zorphy');
      stopwatch.stop();

      expect(
        result.exitCode,
        equals(0),
        reason:
            'dart test test/runtime failed:\n${result.stdout}\n${result.stderr}',
      );

      // Wall gate (issue #395 AC2): skip when CI is unset so a developer's
      // host load never trips it; under CI, assert the bounded scope stays
      // inside `_wallBudget`.
      final ci = Platform.environment['CI'];
      if (ci != null && ci.isNotEmpty) {
        expect(
          stopwatch.elapsed,
          lessThan(_wallBudget),
          reason:
              'dart test test/runtime/ took ${stopwatch.elapsed.inSeconds}s, '
              'over the ${_wallBudget.inSeconds}s budget. The mutation scope '
              'must stay fast and spawn-free; move slow or process-spawning '
              'tests to the proof layer (test/generation/, test/emission/).',
        );
      }
      // The Timeout below is deliberately larger than `_wallBudget` so that,
      // under CI, a genuine hang trips the actionable wall-budget assertion
      // above first rather than this generic backstop (issue #416 nitpick).
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
