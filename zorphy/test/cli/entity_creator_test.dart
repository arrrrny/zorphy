import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/entity_creator.dart` (test pairing rule 9).
///
/// Covers the `EntityCreator` wiring the AST `add-field` rewrite touched:
/// the `ImportResolver` is constructed per call and its added imports are
/// surfaced on `EntityResult.imports`, `dryRun` writes nothing, and a
/// missing entity is a clean failure.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ec_');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  String writeEntity(String className, String body) {
    final snake = className[0].toLowerCase() + className.substring(1);
    final dir = Directory('${tmp.path}/lib/src/domain/entities/$snake');
    dir.createSync(recursive: true);
    final file = File('${dir.path}/$snake.dart');
    file.writeAsStringSync(body);
    return file.path;
  }

  test('addFields surfaces the imports it added on EntityResult.imports',
      () async {
    // A sibling entity on disk so ImportResolver resolves a relative import.
    writeEntity('Bar', 'abstract class \$Bar {\n  String get id;\n}\n');
    final file = writeEntity('Foo', 'abstract class \$Foo {\n  String get id;\n}\n');

    final result = await EntityCreator(
      baseOutputDir: '${tmp.path}/lib/src/domain/entities',
    ).addFields('Foo', [const FieldDefinition(name: 'bar', type: r'$Bar')]);

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.imports, contains("import '../bar/bar.dart';"));
    expect(File(file).readAsStringSync(),
        contains("import '../bar/bar.dart';"));
  });

  test('addFields dryRun leaves the file byte-identical and still reports imports',
      () async {
    writeEntity('Bar', 'abstract class \$Bar {\n  String get id;\n}\n');
    final file = writeEntity('Foo', 'abstract class \$Foo {\n  String get id;\n}\n');
    final before = File(file).readAsStringSync();

    final result = await EntityCreator(
      baseOutputDir: '${tmp.path}/lib/src/domain/entities',
    ).addFields('Foo', [const FieldDefinition(name: 'bar', type: r'$Bar')],
        dryRun: true);

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(File(file).readAsStringSync(), before);
    // The preview still reports the imports that WOULD be added.
    expect(result.imports, contains("import '../bar/bar.dart';"));
  });

  test('a missing entity fails cleanly with a not-found error', () async {
    final result = await EntityCreator(
      baseOutputDir: '${tmp.path}/lib/src/domain/entities',
    ).addFields('Ghost', [const FieldDefinition(name: 'x', type: 'String')]);
    expect(result.isSuccess, isFalse);
    expect(result.error, contains('not found'));
  });

  test('create emits a scaffold and reports its file', () async {
    final result = await EntityCreator(
      baseOutputDir: '${tmp.path}/lib/src/domain/entities',
    ).create(const EntityConfig(name: 'Solo', fields: [
      FieldDefinition(name: 'id', type: 'String'),
    ]));

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.filePath, endsWith('solo.dart'));
  });
}