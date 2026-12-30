import 'dart:io';

import 'package:test/test.dart';

/// Asserts the mutation-ladder ORDER that the #1441 fix requires.
///
/// The pre-fix `scripts/mutation_test_command.sh` ran `--exclude-tags analyzer`
/// and `--tags analyzer` inside Rung 1, so every mutant paid the ~76 s analyzer
/// pass before any cheap pure-unit rung and only then fell through to the ~2 m
/// contract test. The fix reorders the ladder: Rung 1 (broad cheap pure-unit)
/// -> fast pure-unit rungs (CLI, emission unit, migration, MCP unit, annotation
/// suite, the ten paired emitter tests) -> the analyzer pass -> the heavy MCP
/// contract test strictly last.
///
/// This test runs the real ladder with a stubbed `dart` (which logs each
/// invocation and exits 0, so no test actually executes) and asserts the
/// order on the recorded invocations. It fails on the pre-fix script and passes
/// on the fixed one — the discriminating evidence for #1441 AC1.
void main() {
  late String repoRoot;

  setUpAll(() {
    var dir = Directory.current;
    while (true) {
      if (File('${dir.path}/scripts/mutation_test_command.sh').existsSync()) {
        repoRoot = dir.path;
        break;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) {
        fail(
          'could not locate scripts/mutation_test_command.sh above '
          '${Directory.current.path}',
        );
      }
      dir = parent;
    }
  });

  test('fast pure-unit rungs run before the analyzer pass and the heavy '
      'contract strictly last (#1441 AC1)', () async {
    final logDir = Directory.systemTemp.createTempSync('ladder_order_');
    final log = File('${logDir.path}/log')..writeAsStringSync('');
    final stubBin = Directory.systemTemp.createTempSync('ladder_stub_bin');
    final stubDart = File('${stubBin.path}/dart')
      ..writeAsStringSync(
        '#!/usr/bin/env bash\n'
        'printf "%s\\n" "\$*" >> "${log.path}"\n'
        'exit 0\n',
      );
    await Process.run('chmod', ['+x', stubDart.path]);

    final scopeDir = Directory.systemTemp.createTempSync('ladder_scope_');
    final scope = File('${scopeDir.path}/scope.xml')
      ..writeAsStringSync(
        '<?xml version="1.0"?><mutations version="1.2">'
        '<files><file>lib/src/emission/construct_mode.dart</file></files>'
        '<commands><command group="test" expected-return="0" '
        'working-directory="." timeout="900">true</command></commands>'
        '</mutations>',
      );

    ProcessResult result;
    String logText;
    try {
      result = await Process.run(
        'bash',
        [
          '${repoRoot}/scripts/mutation_test_command.sh',
          scope.path,
          'test/runtime',
        ],
        environment: {
          ...Platform.environment,
          'PATH': '${stubBin.path}:${Platform.environment['PATH']}',
        },
      );
      logText = log.readAsStringSync();
    } finally {
      logDir.deleteSync(recursive: true);
      stubBin.deleteSync(recursive: true);
      scopeDir.deleteSync(recursive: true);
    }
    if (result.exitCode != 0) {
      fail('ladder script exited ${result.exitCode}: ${result.stderr}');
    }

    final invocations = logText
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .toList();

    // Rung 1: the broad cheap pure-unit pass (analyzer excluded).
    expect(
      invocations.any(
        (i) =>
            i.contains('--exclude-tags analyzer') && i.contains('test/runtime'),
      ),
      isTrue,
      reason: 'rung 1 (--exclude-tags analyzer) must run',
    );

    // A fast pure-unit rung (CLI/emission/migration unit tests) must run.
    final fastIdx = invocations.indexWhere(
      (i) =>
          i.contains('test/cli/commands') ||
          i.contains('test/migration/v3_codemod_test.dart') ||
          i.contains('polymorphic_matcher_emitter_test') ||
          i.contains('entity_fields_generator_test.dart'),
    );
    expect(
      fastIdx,
      greaterThan(-1),
      reason: 'a fast pure-unit rung must be in the ladder',
    );

    // The analyzer pass must come AFTER the fast pure-unit rungs.
    final analyzerIdx = invocations.indexWhere(
      (i) => i.contains('--tags analyzer'),
    );
    expect(
      analyzerIdx,
      greaterThan(-1),
      reason: 'an analyzer pass must exist in the ladder',
    );
    expect(
      fastIdx,
      lessThan(analyzerIdx),
      reason:
          'fast pure-unit rungs must run BEFORE the --tags analyzer pass '
          '(the #1441 fix; the old script ran --tags analyzer as the 2nd '
          'command with no fast rungs before it)',
    );

    // The heavy MCP contract/evaluated test must run strictly last.
    final heavyIdx = invocations.indexWhere(
      (i) => i.contains('zorphy_mcp_server_contract_test'),
    );
    expect(
      heavyIdx,
      greaterThan(-1),
      reason: 'the heavy MCP contract rung must be in the ladder',
    );
    expect(
      heavyIdx,
      greaterThan(analyzerIdx),
      reason: 'the heavy contract/evaluated test must run strictly LAST',
    );
  });
}
