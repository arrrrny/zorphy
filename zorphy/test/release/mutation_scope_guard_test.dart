import 'dart:io';

import 'package:test/test.dart';

/// Fast mutation scope guard (issue #392, scope C).
///
/// The mutation scope is `test/runtime/` — it MUST have ZERO process spawns
/// and complete in < 90 s, so a mutation sweep (hundreds of mutants × a test
/// run each) is tractable. Process-spawning tests (`dart compile exe`,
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

    test(
      'dart test test/runtime/ completes in < 90 s',
      () {
        final sw = Stopwatch()..start();
        final result = Process.runSync(
          Platform.resolvedExecutable,
          ['test', 'test/runtime'],
          workingDirectory: '$_repoRoot/zorphy',
        );
        sw.stop();

        expect(
          result.exitCode,
          equals(0),
          reason:
              'dart test test/runtime failed:\n${result.stdout}\n${result.stderr}',
        );
        expect(
          sw.elapsedMilliseconds,
          lessThan(90 * 1000),
          reason:
              'test/runtime/ took ${sw.elapsed.inSeconds}s (limit: 90s)',
        );
      },
      timeout: const Timeout(Duration(minutes: 2)),
    );
  });
}
