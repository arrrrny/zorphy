import 'dart:io';

import 'package:test/test.dart';

/// Fast mutation scope guard (issue #392, scope C).
///
/// The mutation scope is `test/runtime/` — it MUST have ZERO process spawns
/// and pass deterministically, so a mutation sweep (hundreds of mutants × a test
/// run each) is tractable. The spawn count is a hard `== 0` gate, and the
/// scope's cost is pinned STRUCTURALLY (issue #1117): only the declared
/// analyzer-backed files may pay an analyzer run, and nothing in the scope
/// sleeps or polls. A wall-clock budget is deliberately not used — it measures
/// host load, not the scope (Hard Rule 4: deterministic CI assertions only).
/// Process-spawning tests (`dart compile exe`,
/// `build_runner`, `Process.run`) are mutation-intractable and belong to the
/// proof layer (`test/emission/`, `test/generation/`, `test/release/`, AOT
/// golden), which is excluded from mutation by declared scope and reported,
/// never hidden.

/// The repository root: this test runs with the `zorphy` package as cwd.
final String _repoRoot = Directory('${Directory.current.path}/..')
    .resolveSymbolicLinksSync();

/// Tokens that indicate a process spawn in a Dart test.
const _spawnTokens = <String>[
  'Process.run',
  'Process.start',
  'Process.runSync',
  'dart compile',
  'build_runner',
];

/// The analyzer-backed files `test/runtime/` is allowed to carry. Each one pays
/// an analyzer run per mutant that the cheap pass leaves alive, so this list is
/// the scope's real cost knob: adding a file here is a deliberate cost increase,
/// not a drive-by. Pinned deterministically by the cost check below.
const _analyzerBackedScopeFiles = <String>[
  'archetype_parser_evaluated_test.dart',
  'intent_emitter_evaluated_test.dart',
  // #1187: resolves the wire-codec fixture with the analyzer so the sweep
  // grades the composed table source in-process. Its spawned end-to-end half
  // lives in test/emission/ (this scope is spawn-free), so what stays here is
  // the analyzer cost only.
  'wire_codec_table_evaluated_test.dart',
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

    test('dart test test/runtime/ passes (exit code)', () {
      // `-j 2`: the fleet's concurrency cap on a shared host (an uncapped
      // suite starved the pool once, arrrrny/forklift#176).
      final result = Process.runSync(Platform.resolvedExecutable, [
        'test',
        '-j',
        '2',
        'test/runtime',
      ], workingDirectory: '$_repoRoot/zorphy');

      expect(
        result.exitCode,
        equals(0),
        reason:
            'dart test test/runtime failed:\n${result.stdout}\n${result.stderr}',
      );
      // The backstop is deliberately generous: the suite runs at the fleet's
      // `-j 2` cap, so it is slower than an uncapped run on a shared host.
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('the fast mutation scope stays structurally bounded (deterministic '
        'cost check)', () {
      // Issue #1117: the wall-clock budget this replaces measured host load,
      // not the scope (Hard Rule 4). The scope's cost is pinned structurally
      // instead: every file is spawn-free (the test above), only the DECLARED
      // analyzer-backed files may pay an analyzer run, and nothing sleeps.
      final runtimeDir = Directory('$_repoRoot/zorphy/test/runtime');
      final analyzerBacked = <String>[];
      final sleeping = <String>[];
      for (final file in runtimeDir.listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        final content = file.readAsStringSync();
        final relative = file.path.replaceFirst(
          '$_repoRoot/zorphy/test/runtime/',
          '',
        );
        // Any analyzer tag, whatever its quoting, spacing or extra tags:
        // `@Tags(['analyzer'])`, `@Tags(["analyzer"])`,
        // `@Tags(['analyzer', 'slow'])`.
        if (RegExp(r'''@Tags\(\s*\[[^\]]*['"]analyzer['"]''')
            .hasMatch(content)) {
          analyzerBacked.add(relative);
        }
        // Any delay, however it is spelled: `sleep(`, `Timer(`,
        // `Timer.periodic(`, `Future.delayed(` and `Future<void>.delayed(`.
        if (RegExp(
          r'(^|[^A-Za-z0-9_])(sleep|Timer(?:\.periodic)?|'
          r'Future(?:<[^>]*>)?\.delayed)\s*\(',
        ).hasMatch(content)) {
          sleeping.add(relative);
        }
      }
      analyzerBacked.sort();
      expect(
        analyzerBacked,
        equals(_analyzerBackedScopeFiles),
        reason:
            'the analyzer-backed files in test/runtime/ are the expensive half '
            'of every mutant run. A new one is a real cost increase: declare '
            'it here deliberately, or move it to the proof layer.',
      );
      expect(
        sleeping,
        isEmpty,
        reason:
            'test/runtime/ must not sleep or poll: a delay is wall time '
            'multiplied by every mutant.\n${sleeping.join('\n')}',
      );
    });
  });
}
