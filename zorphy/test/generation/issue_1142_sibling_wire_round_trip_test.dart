// arrrrny/zorphy#1142: a nested wire-type field declared in a SIBLING library
// must encode through its own `toWire` and decode through the generated
// `fromWire`, so the encoded map survives `jsonEncode`.
//
// The fixture reproduces the real build condition: while `nodes.dart` is
// being generated, the sibling library's part is an output of the same build
// phase and therefore unreadable, so `Sibling` arrives as an InvalidType. The
// builder must still classify it as a wire node from the resolved archetype
// graph (the sibling library is reachable through a barrel export).
//
// The generated parts are the REAL builder output; only the `main()` driver
// is hand-written.

@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:analyzer/dart/element/element.dart';
import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

import '../support/shared_part_builder_harness.dart';

Future<String> _buildPart(Directory dir, String fileName) async {
  final LibraryElement root = await resolveSharedPartRoot(dir.path, fileName);
  final buildStep = CapturingBuildStep(SingleLibraryResolver(root), {
    'lib/nodes.dart': 'd1',
  }, inputId: AssetId('test_pkg', 'lib/$fileName'));
  await zorphyBuilder(BuilderOptions.empty).build(buildStep);
  return buildStep.written.values.single;
}

void main() {
  test('a sibling-declared wire type round-trips through jsonEncode', () async {
    final root = Directory('test/.issue1142_round_trip_tmp').absolute
      ..createSync(recursive: true);
    final dir = root.createTempSync('fixture_');
    addTearDown(() {
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    File('${dir.path}/sibling.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
      "part 'sibling.zorphy.dart';\n\n"
      '@ZorphyValue()\n'
      r'abstract class $Sibling {'
      '\n'
      '  String get id;\n'
      '}\n',
    );
    File('${dir.path}/barrel.dart')
        .writeAsStringSync("export 'sibling.dart';\n");
    File('${dir.path}/nodes.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
      "import 'barrel.dart';\n"
      "part 'nodes.zorphy.dart';\n\n"
      '@ZorphyEntity(principalKey: #id)\n'
      r'abstract class $Holder {'
      '\n'
      '  String get id;\n'
      '  Sibling get sibling;\n'
      '}\n',
    );

    // nodes.dart FIRST, while sibling.zorphy.dart does not exist: that is the
    // same-phase invisibility a real build resolves in.
    final nodesPart = await _buildPart(dir, 'nodes.dart');
    final siblingPart = await _buildPart(dir, 'sibling.dart');
    File('${dir.path}/nodes.zorphy.dart').writeAsStringSync(nodesPart);
    File('${dir.path}/sibling.zorphy.dart').writeAsStringSync(siblingPart);
    File('${dir.path}/main.dart').writeAsStringSync(r'''
import 'dart:convert';

import 'barrel.dart';
import 'nodes.dart';

void main() {
  final holder = Holder.fromTrusted(
    id: 'h1',
    sibling: Sibling.fromTrusted(id: 's1'),
  );
  final encoded = jsonEncode(holder.toWire());
  final decoded = Holder.fromWire(
    jsonDecode(encoded) as Map<String, Object?>,
  );
  if (!decoded.isOk) {
    throw StateError('decode failed: $decoded');
  }
  if (decoded.valueOrNull != holder) {
    throw StateError('round trip mismatch: ${decoded.valueOrNull} != $holder');
  }
  print('ROUNDTRIP-OK');
}
''');

    final result = Process.runSync(
      Platform.resolvedExecutable,
      ['run', '${dir.path}/main.dart'],
      stdoutEncoding: const SystemEncoding(),
      stderrEncoding: const SystemEncoding(),
    );
    final output = '${result.stdout}\n${result.stderr}';
    expect(result.exitCode, 0, reason: 'generated program failed:\n$output');
    expect(output, contains('ROUNDTRIP-OK'));
  });
}
