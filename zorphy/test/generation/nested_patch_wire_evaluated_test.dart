// Evaluated proof for zorphy#1035: a generated `<Entity>Patch.fromWire` must
// decode a field whose type is another Zorphy node through that node's OWN
// `fromWire`, exactly like the entity boundary codec does.
//
// The program is composed by `test/support/nested_patch_program.dart` from the
// REAL emitter output; nothing about the wire codec is hand-written.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:test/test.dart';

import '../support/nested_patch_program.dart';

void main() {
  test('a patch decodes and encodes a nested Zorphy field (#1035)', () {
    final directory = Directory(
      'example/.dart_tool/zorphy_1035_runtime',
    ).absolute..createSync(recursive: true);
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    final file = File('${directory.path}/nested_patch_program.dart')
      ..writeAsStringSync(nestedPatchProgram());

    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['run', file.path],
      workingDirectory: 'example',
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );
    final output = '${result.stdout}\n${result.stderr}';
    expect(result.exitCode, 0, reason: 'generated program failed:\n$output');
    expect(output, contains(nestedPatchMarker));
  });
}
