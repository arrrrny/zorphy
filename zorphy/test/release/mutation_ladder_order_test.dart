import 'dart:io';

import 'package:test/test.dart';

/// Asserts the mutation-ladder ORDER that the #1441 fix requires, and — per
/// the #1662 review — that the three compiler-backed paired emitter suites
/// are not in the cheap phase, that the narrow-target path still runs the
/// shared format preflight, and that the heavy contract test is the
/// manifest's FINAL command and not duplicated inside the script.
///
/// The ladder-order test runs the real script with a stubbed `dart` (which
/// logs each invocation and exits 0, so no test actually executes) and
/// asserts the order on the recorded invocations. It fails on the pre-fix
/// script and passes on the fixed one — the discriminating evidence for
/// #1441 AC1 and the #1662 review findings.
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

  /// Runs the real script with a stubbed `dart` that logs every invocation
  /// and exits 0, and returns the recorded argv lines in order.
  Future<List<String>> runScript(String testTarget) async {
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

    String logText = '';
    try {
      final result = await Process.run(
        'bash',
        ['$repoRoot/scripts/mutation_test_command.sh', scope.path, testTarget],
        environment: {
          ...Platform.environment,
          'PATH': '${stubBin.path}:${Platform.environment['PATH']}',
        },
      );
      if (result.exitCode != 0) {
        fail('ladder script exited ${result.exitCode}: ${result.stderr}');
      }
      logText = log.readAsStringSync();
    } finally {
      logDir.deleteSync(recursive: true);
      stubBin.deleteSync(recursive: true);
      scopeDir.deleteSync(recursive: true);
    }
    return logText.split('\n').where((l) => l.trim().isNotEmpty).toList();
  }

  /// Analyzer-backed invocations: the `--tags analyzer` pass AND the
  /// analyzer-backed files on the tagged-free leg (bare_identifier /
  /// polymorphic_ir / issue_823_const_constructor / intent_emitter_evaluated).
  /// Recognizing both is required, or a fast rung placed between them would
  /// slip past a first-match predicate (the #1662 review).
  bool isAnalyzerBacked(String i) =>
      i.contains('--tags analyzer') ||
      i.contains('test/parser/bare_identifier_test.dart') ||
      i.contains('test/parser/polymorphic_ir_test.dart') ||
      i.contains('test/emission/issue_823_const_constructor_test.dart') ||
      i.contains('test/runtime/intent_emitter_evaluated_test.dart');

  /// Fast pure-unit rungs: CLI, cheap emission parts, wire-codec, migration,
  /// the polymorphic_class_emitter DIRECTORY (not the compiler-backed
  /// _test.dart), variant_scanner, the MCP unit suites and the seven pure
  /// paired emitter tests.
  bool isFastRung(String i) =>
      i.contains('--exclude-tags analyzer') ||
      i.contains('test/cli/commands') ||
      i.contains('test/cli/utils/field_parser_test.dart') ||
      i.contains(
        'test/emission/entity_descriptor_generator/sections_b_test.dart',
      ) ||
      i.contains(
        'test/contract_test/contract_test_ast_emitter/boundary_rows_test.dart',
      ) ||
      i.contains(
        'test/emission/boundary_codec_emitter/encode_typeparams_test.dart',
      ) ||
      i.contains(
        'test/emission/boundary_codec_emitter/towire_body_test.dart',
      ) ||
      i.contains('test/emission/wire_codec_table_emitter_test.dart') ||
      i.contains('test/migration/v3_codemod_test.dart') ||
      (i.contains('test/emission/polymorphic_class_emitter') &&
          !i.contains('_test.dart')) ||
      i.contains('test/emission/variant_scanner_test.dart') ||
      i.contains('test/mcp/zorphy_mcp_server/definitions_test.dart') ||
      i.contains('test/mcp/zorphy_mcp_server/more_tools_test.dart') ||
      i.contains('test/emission/archetype_composer_test.dart') ||
      i.contains('test/emission/entity_fields_generator_test.dart') ||
      i.contains('test/emission/json_pointer_emitter_test.dart') ||
      i.contains('test/emission/lens_emitter_test.dart') ||
      i.contains('test/emission/polymorphic_matcher_emitter_test.dart') ||
      i.contains('test/emission/polymorphic_morphing_emitter_test.dart') ||
      i.contains('test/emission/construct_mode_test.dart');

  /// The three compiler-backed paired emitter suites (#1662 review): they run
  /// generated code / dependency resolution, so they must NOT be in the cheap
  /// phase — they belong after the analyzer pass.
  bool isCompilerBackedFile(String i) =>
      i.contains('test/emission/boundary_codec_emitter_test.dart') ||
      i.contains('test/emission/mock_fixture_emitter_test.dart') ||
      i.contains('test/emission/polymorphic_class_emitter_test.dart');

  test('fast pure-unit rungs run before EVERY analyzer-backed rung and the '
      'compiler-backed suites run after the analyzer pass (#1441 AC1, #1662)', () async {
    final invocations = await runScript('test/runtime');

    // Rung 1: the broad cheap pure-unit pass (analyzer excluded).
    expect(
      invocations.any(
        (i) =>
            i.contains('--exclude-tags analyzer') && i.contains('test/runtime'),
      ),
      isTrue,
      reason: 'rung 1 (--exclude-tags analyzer) must run',
    );

    final fastIdxs = [
      for (var i = 0; i < invocations.length; i++)
        if (isFastRung(invocations[i])) i,
    ];
    final analyzerIdxs = [
      for (var i = 0; i < invocations.length; i++)
        if (isAnalyzerBacked(invocations[i])) i,
    ];
    final compilerIdxs = [
      for (var i = 0; i < invocations.length; i++)
        if (isCompilerBackedFile(invocations[i])) i,
    ];

    expect(
      fastIdxs,
      isNotEmpty,
      reason: 'a fast pure-unit rung must be in the ladder',
    );
    expect(
      analyzerIdxs,
      isNotEmpty,
      reason: 'an analyzer pass must exist in the ladder',
    );

    expect(
      fastIdxs.last < analyzerIdxs.first,
      isTrue,
      reason:
          'every fast pure-unit rung must run before EVERY analyzer-backed '
          'rung (the #1441 fix; the old script ran --tags analyzer as the 2nd '
          'command with no fast rungs before it)',
    );

    expect(
      compilerIdxs,
      isNotEmpty,
      reason:
          'the three compiler-backed paired emitter suites must be in '
          'the ladder',
    );
    expect(
      compilerIdxs.every((i) => i > analyzerIdxs.last),
      isTrue,
      reason:
          'the compiler-backed suites (boundary codec, mock fixture, '
          'polymorphic class) must run after the analyzer pass, not in the '
          'cheap phase (the #1662 review finding)',
    );
  });

  test('the narrow analyzer target skips the ladder but still runs the shared '
      'format preflight (#1662 review)', () async {
    final invocations = await runScript(
      'test/runtime/archetype_parser_evaluated_test.dart',
    );

    expect(
      invocations.any(
        (i) => i.contains('archetype_parser_evaluated_test.dart'),
      ),
      isTrue,
      reason: 'the narrow target test must still run',
    );
    expect(
      invocations.where((i) => i.contains('--exclude-tags analyzer')),
      isEmpty,
      reason: 'the narrow path must skip the ladder rungs',
    );
    expect(
      invocations.last.contains('format --output=none'),
      isTrue,
      reason:
          'the narrow path must still run the shared format preflight '
          'instead of exiting early before it',
    );
  });

  test('the heavy contract test is the manifest\'s final command and is not '
      'duplicated in the script (#1662 review)', () {
    final manifest = File('$repoRoot/zorphy/mutation-scope.xml')
        .readAsStringSync();
    final commands = RegExp(r'<command[^>]*>(.*?)</command>')
        .allMatches(manifest)
        .map((m) => m.group(1)!.trim())
        .toList();

    final contractIdx = commands.indexWhere(
      (c) => c.contains('zorphy_mcp_server_contract_test'),
    );
    expect(
      contractIdx,
      greaterThan(-1),
      reason: 'the manifest must grade the MCP barrel contract test',
    );
    expect(
      contractIdx,
      commands.length - 1,
      reason:
          'the contract test must be the manifest\'s FINAL command — a '
          'script-internal copy would run before the suites that follow the '
          'script (the #1662 review finding)',
    );

    final script = File('$repoRoot/scripts/mutation_test_command.sh')
        .readAsStringSync();
    expect(
      script.contains('zorphy_mcp_server_contract_test'),
      isFalse,
      reason:
          'the contract invocation must live only in the manifest\'s final '
          'rung, not duplicated in the script (the #1662 review finding)',
    );
  });
}
