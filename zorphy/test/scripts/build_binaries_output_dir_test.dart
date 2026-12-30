import 'dart:io';

import 'package:test/test.dart';

/// Regression for #1571: `scripts/build-binaries.sh` must resolve a RELATIVE
/// output directory against the repo root before it `cd zorphy`, so a relative
/// `OUTPUT_DIR` lands in the caller's target directory instead of inside
/// `zorphy/`.
///
/// The `dart` binary on PATH is a recorder: it writes exactly the `-o` target
/// it is handed, resolving it against the script's CWD the way the real
/// compiler would. The defect under test is output-path resolution, not
/// compilation, so a real `dart compile exe` would only slow the test down
/// without exercising any new behavior — the recorder leaves every path
/// decision of the script intact and faithful.
///
/// The script is handed a unique RELATIVE scratch directory (a per-run name
/// that cannot collide with a developer's own tree) and the test cleans only
/// that scratch — in its fixed location and in the buggy `zorphy/` leak — plus
/// the legacy `zorphy/dist` leak. It never deletes a developer's `<repo>/dist`.
void main() {
  late Directory repoRoot;
  late Directory stubBin;
  late File absTargets;
  late String? scratchName;
  late String scratchAbs;

  setUp(() async {
    repoRoot = await _findRepoRoot();
    scratchName =
        'build-binaries-test-${DateTime.now().microsecondsSinceEpoch}';
    scratchAbs = '${repoRoot.path}${Platform.pathSeparator}$scratchName';

    // Hermetic start: remove only this test's own scratch (fixed location and
    // its `zorphy/` leak) and the legacy `zorphy/dist` — never a developer's
    // `<repo>/dist`.
    await _rmIfExists(scratchAbs);
    await _rmIfExists(
      '${repoRoot.path}${Platform.pathSeparator}zorphy'
      '${Platform.pathSeparator}$scratchName',
    );
    await _rmIfExists(
      '${repoRoot.path}${Platform.pathSeparator}zorphy'
      '${Platform.pathSeparator}dist',
    );

    stubBin = await Directory.systemTemp.createTemp('zorphy-build-binaries-');
    absTargets = File('${stubBin.path}/abs-targets.txt');
    final stub = File('${stubBin.path}/dart');
    const template = r'''#!/usr/bin/env bash
# recorder: log every invocation; for `compile exe ... -o OUT` write OUT
# (resolved against the CWD the script left it in) and log the absolute path.
printf '%s\n' "$*" >> '__CALLS_LOG__'
out=""
prev=""
for a in "$@"; do
  if [[ "$prev" == "-o" ]]; then out="$a"; fi
  prev="$a"
done
if [[ -n "$out" ]]; then
  mkdir -p "$(dirname "$out")"
  abs="$(cd "$(dirname "$out")" && pwd)/$(basename "$out")"
  printf 'stub-binary\n' > "$abs"
  printf '%s\n' "$abs" >> '__ABS_TARGETS__'
fi
exit 0
''';
    await stub.writeAsString(
      template
          .replaceAll('__CALLS_LOG__', '${stubBin.path}/calls.log')
          .replaceAll('__ABS_TARGETS__', absTargets.path),
    );
    // Dart's File has no chmod; make the stub executable.
    await Process.run('chmod', ['755', stub.path]);
    await absTargets.writeAsString('');
  });

  tearDown(() async {
    await stubBin.delete(recursive: true);
    if (scratchName != null) {
      await _rmIfExists(scratchAbs);
      await _rmIfExists(
        '${repoRoot.path}${Platform.pathSeparator}zorphy'
        '${Platform.pathSeparator}$scratchName',
      );
    }
    await _rmIfExists(
      '${repoRoot.path}${Platform.pathSeparator}zorphy'
      '${Platform.pathSeparator}dist',
    );
  });

  test('scripts/build-binaries.sh <relative-output-dir> resolves it before '
      'cd zorphy (binaries land in that dir, not under zorphy/)', () async {
    final result = await Process.run(
      'bash',
      ['${repoRoot.path}/scripts/build-binaries.sh', './$scratchName'],
      workingDirectory: repoRoot.path,
      environment: {
        ...Platform.environment,
        'PATH': '${stubBin.path}:${Platform.environment['PATH']}',
      },
    );

    expect(
      result.exitCode,
      0,
      reason: 'script failed:\n${result.stdout}\n${result.stderr}',
    );

    final targets = absTargets.existsSync()
        ? absTargets
              .readAsLinesSync()
              .where((l) => l.trim().isNotEmpty)
              .toList()
        : <String>[];
    expect(
      targets,
      hasLength(2),
      reason: 'expected CLI + MCP compile targets, got: $targets',
    );

    for (final t in targets) {
      expect(
        t.startsWith(scratchAbs),
        isTrue,
        reason:
            'binary target $t escaped the requested relative output '
            './$scratchName',
      );
      expect(
        t.startsWith(
          '${repoRoot.path}${Platform.pathSeparator}zorphy'
          '${Platform.pathSeparator}dist',
        ),
        isFalse,
        reason: 'binary target $t landed in zorphy/dist',
      );
    }
    expect(
      File(
        '${repoRoot.path}${Platform.pathSeparator}zorphy'
        '${Platform.pathSeparator}dist',
      ).existsSync(),
      isFalse,
      reason:
          'zorphy/dist was created — a relative OUTPUT_DIR was '
          'resolved after `cd zorphy`',
    );
  });
}

Future<Directory> _findRepoRoot() async {
  var dir = Directory.current;
  while (true) {
    if (File('${dir.path}/scripts/build-binaries.sh').existsSync()) return dir;
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'could not locate repo root (scripts/build-binaries.sh) '
        'from ${Directory.current.path}',
      );
    }
    dir = parent;
  }
}

Future<void> _rmIfExists(String path) async {
  final d = Directory(path);
  if (d.existsSync()) await d.delete(recursive: true);
}
