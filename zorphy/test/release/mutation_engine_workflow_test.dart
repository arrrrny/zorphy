import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('active mutation workflows invoke the replacement package executable', () {
    var root = Directory.current;
    while (!Directory('${root.path}/.github/workflows').existsSync()) {
      if (root.parent.path == root.path) {
        fail('no .github/workflows above ${Directory.current.path}');
      }
      root = root.parent;
    }

    final offenders = <String>[];
    final workflows = Directory('${root.path}/.github/workflows');
    for (final entity in workflows.listSync()) {
      if (entity is! File) continue;
      if (!entity.path.endsWith('.yml') && !entity.path.endsWith('.yaml')) {
        continue;
      }
      final lines = entity.readAsLinesSync();
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        if (line.trimLeft().startsWith('#')) continue;
        if (RegExp(r'\bdart run mutation_test(?:\s|$)').hasMatch(line)) {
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
