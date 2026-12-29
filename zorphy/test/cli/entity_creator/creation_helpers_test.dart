import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/entity_creator/creation_helpers.dart`
/// (test pairing rule 9): the `_EntityCreatorCreation` extension exercised
/// through `EntityCreator.create`.
void main() {
  late Directory tmp;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zorphy_creation_helpers_');
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('writes the scaffold to the effective output directory', () async {
    final out = p.join(tmp.path, 'lib', 'src', 'domain', 'entities');
    final result = await EntityCreator(baseOutputDir: tmp.path).create(
      EntityConfig(
        name: 'Todo',
        outputDir: out,
        fields: const [FieldDefinition(name: 'title', type: 'String')],
      ),
    );

    expect(result.isSuccess, isTrue, reason: result.error);
    expect(result.filePath, startsWith(out));
    expect(
      File(result.filePath).readAsStringSync(),
      contains('String get title;'),
    );
  });

  test('rejects an intent scaffold without replaySafe', () async {
    final result = await EntityCreator(baseOutputDir: tmp.path).create(
      const EntityConfig(name: 'Refresh', archetype: ZorphyArchetype.intent),
    );

    expect(result.isSuccess, isFalse);
    expect(result.error, contains('replaySafe'));
  });

  test('rejects a union scaffold with no variants', () async {
    final result = await EntityCreator(baseOutputDir: tmp.path).create(
      const EntityConfig(name: 'Result', archetype: ZorphyArchetype.union),
    );

    expect(result.isSuccess, isFalse);
    expect(result.error, contains('variant'));
  });
}
