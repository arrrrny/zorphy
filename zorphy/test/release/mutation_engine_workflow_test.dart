import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('active mutation invocations use the replacement package executable', () {
    var root = Directory.current;
    while (!Directory('${root.path}/.github/workflows').existsSync()) {
      if (root.parent.path == root.path) {
        fail('no .github/workflows above ${Directory.current.path}');
      }
      root = root.parent;
    }

    // Scan the workflows AND the shell gates beside them: the stale reference
    // this guard exists for lived in `scripts/tdd_artifact_gate.sh`, so a
    // workflow-only scan reads green while the migration is not complete.
    final files = <File>[
      ...Directory('${root.path}/.github/workflows')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml')),
      ...Directory('${root.path}/scripts')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sh')),
    ];

    final offenders = <String>[];
    for (final entity in files) {
      final lines = entity.readAsLinesSync();
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        if (line.trimLeft().startsWith('#')) continue;
        // Strip a trailing comment first: `dart run zuraffa_mutation_test # was
        // dart run mutation_test` runs only the replacement executable.
        final command = line.replaceFirst(RegExp(r'\s#.*$'), '');
        // Cover the alternate invocations the old package accepted: `pub run`,
        // `:executable`, and any run of whitespace between tokens. The
        // `(?::|\s|$)` tail keeps the full-token boundary, so
        // `zuraffa_mutation_test` still passes.
        if (RegExp(r'\bdart\s+(?:pub\s+)?run\s+mutation_test(?::|\s|$)')
            .hasMatch(command)) {
          offenders.add('${entity.path}:${index + 1}: $line');
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason:
          'dart run resolves the package name, not an executable alias; '
          'use dart run zuraffa_mutation_test after the #1213 dependency swap',
    );
  });
}
