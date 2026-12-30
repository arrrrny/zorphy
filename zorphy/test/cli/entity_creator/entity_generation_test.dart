import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/entity_creator/entity_generation.dart`
/// (test pairing rule 9): the createEnum / generateSubtypeFiles /
/// generateInlineSubtypes logic relocated into this part under #1581. Exercised
/// through the public `EntityCreator` methods the part backs (real delegators),
/// so the `show EntityCreator` importers keep resolving them.
void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('zorphy_eg_'));
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('createEnum emits wire values and escapes reserved words', () async {
    final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
      EnumConfig(
        name: 'Status',
        outputDir: tmp.path,
        values: const ['active', 'inactive:INACTIVE', ' as ', ''],
      ),
    );

    expect(result.isSuccess, isTrue, reason: result.error);
    // #1455: no dead @JsonValue emission; the member is the wire address.
    expect(result.content, isNot(contains('json_annotation')));
    expect(result.content, contains('enum Status {'));
    expect(result.content, contains('inactive'));
    expect(result.content, contains('as_'));
    expect(result.content, isNot(contains('@JsonValue')));
  });

  test('generateSubtypeFiles honors a name:wireValue subtype', () async {
    final results = await EntityCreator(baseOutputDir: tmp.path)
        .generateSubtypeFiles(
          EntityConfig(
            name: 'Shape',
            outputDir: p.join(tmp.path, 'shape'),
            isSealed: true,
            explicitSubtypes: const ['Square:SHAPE_SQUARE'],
          ),
          {
            'Square': const [FieldDefinition(name: 'side', type: 'double')],
          },
        );

    expect(results.single.className, 'Square');
    expect(results.single.content, contains('double get side;'));
    expect(results.single.content, contains("import '../shape/shape.dart';"));
  });

  test(
    'generateInlineSubtypes emits inline sources for a sealed parent',
    () async {
      final results = await EntityCreator(baseOutputDir: tmp.path)
          .generateInlineSubtypes(
            const EntityConfig(
              name: 'Shape',
              isSealed: true,
              explicitSubtypes: [r'$Circle', 'Square'],
            ),
            {
              r'$Circle': const [
                FieldDefinition(name: 'radius', type: 'double'),
              ],
            },
          );

      expect(results.map((r) => r.className), ['Circle', 'Square']);
      expect(results.first.content, contains(r'class $Circle'));
      expect(results.first.content, contains('double get radius;'));
      expect(results.first.filePath, isEmpty);
    },
  );
}
