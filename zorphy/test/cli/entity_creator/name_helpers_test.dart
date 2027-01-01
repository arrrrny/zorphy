import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/entity_creator/name_helpers.dart`
/// (test pairing rule 9): the name-formatting helpers (PascalCase, snake_case,
/// identifier validity, quote/unquote) relocated into this part under #1581,
/// exercised through the public API that calls them.
void main() {
  late Directory tmp;
  setUp(() async => tmp = await Directory.systemTemp.createTemp('zorphy_nh_'));
  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test(
    'a dashed subtype name formats the class and writes the snake_case file',
    () async {
      final out = p.join(tmp.path, 'shape');
      final results = await EntityCreator(baseOutputDir: out)
          .generateSubtypeFiles(
            EntityConfig(
              name: 'Shape',
              outputDir: out,
              isSealed: true,
              explicitSubtypes: const ['My-Kid'],
            ),
            const {
              'My-Kid': [FieldDefinition(name: 'side', type: 'double')],
            },
          );

      expect(results.single.className, 'MyKid');
      expect(File(p.join(out, 'my_kid', 'my_kid.dart')).existsSync(), isTrue);
    },
  );

  test('a reserved-word principal-key component is rejected '
      '(_isValidDartIdentifier/_dartKeywords)', () async {
    final result = await EntityCreator(baseOutputDir: tmp.path).create(
      EntityConfig(name: 'Thing', outputDir: tmp.path, principalKey: 'class'),
    );

    expect(result.isSuccess, isFalse);
    expect(result.error, contains('Invalid principal key'));
  });
}
