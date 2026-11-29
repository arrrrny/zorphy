import 'dart:io';

import 'package:test/test.dart';

/// Fast mutation scope guard (issue #392, scope C).
///
/// The mutation scope is `test/runtime/` + pure-unit emitters — it MUST trend
/// toward < 30 s with ZERO process spawns, so a mutation sweep (hundreds of
/// mutants × a test run each) is tractable. Process-spawning tests
/// (`dart compile exe`, `build_runner`, `Process.run`) are mutation-intractable
/// and belong to the proof layer (`test/emission/`, `test/release/`, AOT
/// golden), which is excluded from mutation by declared scope and reported,
/// never hidden.
///
/// The current tree still carries process spawns under `test/runtime/` (the
/// structural gap this issue names). Rather than fail on a pre-existing
/// condition the issue did not ask to refactor, this guard is a **baseline
/// ratchet**: it records the current spawn-file count and fails only if it
/// GROWS. The baseline is the honest starting point; the target is zero.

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

/// The recorded baseline: the number of `test/runtime/` files that spawn a
/// process at the time this gate was written (issue #392). Lower it as files
/// move to the proof layer; never raise it.
const _spawnFileBaseline = 10;

void main() {
  group('fast mutation scope (issue #392)', () {
    test('test/runtime/ spawn-file count does not grow past the baseline', () {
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
        lessThanOrEqualTo(_spawnFileBaseline),
        reason:
            'the fast mutation scope (test/runtime/) gained process-spawning '
            'files (${spawnFiles.length} > baseline $_spawnFileBaseline). Move '
            'process-spawning tests to the proof layer (test/emission/ or '
            'test/release/):\n${spawnFiles.join('\n')}',
      );
    });
  });
}
