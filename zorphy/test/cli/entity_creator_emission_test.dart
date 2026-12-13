import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/zorphy.dart';

void main() {
  group('EntityCreator source emission', () {
    late Directory tmp;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('zorphy_382_');
    });

    tearDown(() async {
      await tmp.delete(recursive: true);
    });

    test('enum barrel is emitted as a sorted Dart library', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      for (final config in [
        EnumConfig(name: 'Zebra', values: ['Z'], outputDir: tmp.path),
        EnumConfig(name: 'Alpha', values: ['A'], outputDir: tmp.path),
      ]) {
        final result = await creator.createEnum(config);
        expect(result.isSuccess, isTrue, reason: result.error);
      }

      final source = await File(p.join(tmp.path, 'enums', 'index.dart'))
          .readAsString();
      expect(source, contains('library enums;'));
      expect(source, contains("export 'alpha.dart';"));
      expect(source, contains("export 'zebra.dart';"));
      expect(
        source.indexOf("export 'alpha.dart';"),
        lessThan(source.indexOf("export 'zebra.dart';")),
      );
      expect(parseString(content: source).errors, isEmpty);
    });

    test(
      'addFields emits getters and preserves the surrounding source',
      () async {
        final entityDir = Directory(p.join(tmp.path, 'todo'));
        await entityDir.create(recursive: true);
        final file = File(p.join(entityDir.path, 'todo.dart'));
        await file.writeAsString('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

abstract class \$Todo {
  String get id;
}
''');

        final result = await EntityCreator(baseOutputDir: tmp.path)
            .addFields('Todo', [
              FieldDefinition(name: 'title', type: 'String', jsonName: "a'b"),
              FieldDefinition(name: 'count', type: 'int'),
            ], outputDir: tmp.path);

        expect(result.isSuccess, isTrue, reason: result.error);
        expect(
          result.content,
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        );
        expect(result.content, contains('abstract class \$Todo {'));
        expect(result.content, contains(r"@JsonKey(name: 'a\'b')"));
        expect(result.content, contains('String get title;'));
        expect(result.content, contains('int get count;'));
        expect(
          result.content.indexOf('String get title;'),
          lessThan(result.content.indexOf('int get count;')),
        );
        expect(parseString(content: result.content).errors, isEmpty);
      },
    );

    test('--index emits repeatable @ZorphyIndex annotations', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Listing',
          outputDir: tmp.path,
          principalKey: 'sellerId,sku',
          indexes: const [
            IndexDefinition(['sellerId', 'channel']),
            IndexDefinition(['sellerId', 'sku'], unique: true),
            IndexDefinition(['price']),
          ],
          fields: const [
            FieldDefinition(name: 'sellerId', type: 'String'),
            FieldDefinition(name: 'sku', type: 'String'),
            FieldDefinition(name: 'channel', type: 'String'),
            FieldDefinition(name: 'price', type: 'double'),
          ],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.content, contains('@ZorphyIndex([#sellerId, #channel])'));
      expect(
        result.content,
        contains('@ZorphyIndex([#sellerId, #sku], unique: true)'),
      );
      expect(result.content, contains('@ZorphyIndex(#price)'));
      // Declaration order is preserved: the annotation list is the index list.
      expect(
        result.content.indexOf('@ZorphyIndex([#sellerId, #channel])'),
        lessThan(result.content.indexOf('@ZorphyIndex([#sellerId, #sku]')),
      );
      expect(parseString(content: result.content).errors, isEmpty);
    });

    test(
      '--index parses a ":unique" suffix and rejects an empty field list',
      () {
        final unique = IndexDefinition.parse('sellerId,sku:unique');
        expect(unique.fields, ['sellerId', 'sku']);
        expect(unique.unique, isTrue);
        final plain = IndexDefinition.parse('price');
        expect(plain.fields, ['price']);
        expect(plain.unique, isFalse);
        expect(() => IndexDefinition.parse(' :unique'), throwsArgumentError);
        expect(() => IndexDefinition.parse('a,a'), throwsArgumentError);
      },
    );

    test('--index on a non-entity archetype is rejected', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Marker',
          outputDir: tmp.path,
          archetype: ZorphyArchetype.value,
          indexes: const [
            IndexDefinition(['sku']),
          ],
          fields: const [FieldDefinition(name: 'sku', type: 'String')],
        ),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('only supported for entity'));
    });

    test('a non-identifier index component is rejected', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Listing',
          outputDir: tmp.path,
          principalKey: 'id',
          indexes: const [
            IndexDefinition(['sku:uniq']),
          ],
          fields: const [
            FieldDefinition(name: 'id', type: 'String'),
            FieldDefinition(name: 'sku', type: 'String'),
          ],
        ),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Invalid index component'));
    });

    test('a COMPOSITE --principal-key emits the ordered symbol list', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'CatalogItem',
          outputDir: tmp.path,
          principalKey: 'sellerId,sku',
          fields: const [
            FieldDefinition(name: 'sellerId', type: 'String'),
            FieldDefinition(name: 'sku', type: 'String'),
            FieldDefinition(name: 'title', type: 'String'),
          ],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      // The annotation carries the ORDERED list — declaration order is the
      // identity order every digest and key map walks (issue #843).
      expect(
        result.content,
        contains(r'@ZorphyEntity(principalKey: [#sellerId, #sku])'),
      );
      // Every component is a declared field, so the resolver's ZORPHY_E001
      // (a key naming no field) cannot fire on the scaffold.
      expect(result.content, contains('String get sellerId;'));
      expect(result.content, contains('String get sku;'));
      expect(parseString(content: result.content).errors, isEmpty);
    });

    test('a missing composite component is still declared', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Offer',
          outputDir: tmp.path,
          principalKey: 'sellerId,sku',
          fields: const [],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.content, contains('String get sellerId;'));
      expect(result.content, contains('String get sku;'));
    });

    test('an empty principal key is rejected', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(name: 'Broken', outputDir: tmp.path, principalKey: ' , '),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('at least one principal key field'));
    });

    test('a dry run reports the path without writing the file', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(name: 'Preview', outputDir: tmp.path, dryRun: true),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.created, isTrue);
      expect(result.filePath, p.join(tmp.path, 'preview', 'preview.dart'));
      expect(File(result.filePath).existsSync(), isFalse);
    });

    test('create writes the scaffold and its subtype files', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Shape',
          outputDir: tmp.path,
          isSealed: true,
          generateSubtypes: true,
          explicitSubtypes: const ['Circle', 'Square'],
          variants: const [UnionVariantDefinition(name: 'Circle')],
          fields: const [FieldDefinition(name: 'kind', type: 'String')],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(File(result.filePath).existsSync(), isTrue);
      final circle = File(p.join(tmp.path, 'circle', 'circle.dart'));
      expect(circle.existsSync(), isTrue);
      expect(await circle.readAsString(), contains(r'implements $Shape'));
      expect(
        File(p.join(tmp.path, 'square', 'square.dart')).existsSync(),
        isTrue,
      );
    });

    test('a union needs a variant, a unique name and a real factory', () async {
      Future<String?> errorFor(EntityConfig config) async {
        final result = await EntityCreator(baseOutputDir: tmp.path)
            .create(config.copyWith(outputDir: tmp.path));
        return result.isSuccess ? null : result.error;
      }

      expect(
        await errorFor(
          const EntityConfig(name: 'Shape', archetype: ZorphyArchetype.union),
        ),
        contains('at least one --variant'),
      );
      expect(
        await errorFor(
          const EntityConfig(
            name: 'Shape',
            archetype: ZorphyArchetype.union,
            variants: [
              UnionVariantDefinition(name: 'Circle'),
              UnionVariantDefinition(name: 'Circle'),
            ],
          ),
        ),
        contains('Duplicate union variant: Circle'),
      );
      expect(
        await errorFor(
          const EntityConfig(
            name: 'Shape',
            archetype: ZorphyArchetype.union,
            variants: [UnionVariantDefinition(name: 'default')],
          ),
        ),
        contains('Invalid union variant factory name: default'),
      );
      expect(
        await errorFor(
          const EntityConfig(
            name: 'Shape',
            archetype: ZorphyArchetype.union,
            variants: [UnionVariantDefinition(name: '1bad')],
          ),
        ),
        contains('Invalid union variant name'),
      );
    });

    test('an intent without replaySafe and a bad key are rejected', () async {
      final intent = await EntityCreator(baseOutputDir: tmp.path).create(
        const EntityConfig(name: 'Click', archetype: ZorphyArchetype.intent),
      );
      expect(intent.isSuccess, isFalse);
      expect(intent.error, contains('replaySafe'));

      final key = await EntityCreator(baseOutputDir: tmp.path)
          .create(const EntityConfig(name: 'Bad', principalKey: '1bad'));
      expect(key.isSuccess, isFalse);
      expect(key.error, contains('Invalid principal key: 1bad'));
    });

    test('createEnum handles wire values, reserved words and blanks', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
        EnumConfig(
          name: 'Status',
          outputDir: tmp.path,
          values: const ['active', 'inactive:INACTIVE', ' as ', ''],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(
        result.content,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
      expect(result.content, contains('enum Status {'));
      expect(result.content, contains("@JsonValue('INACTIVE')"));
      // A reserved word is escaped as a member but keeps its wire name.
      expect(result.content, contains('as_'));
      expect(result.content, contains("@JsonValue('as')"));
      expect(result.content, isNot(contains('@JsonValue(\'active\')')));

      final index = await File(p.join(tmp.path, 'enums', 'index.dart'))
          .readAsString();
      expect(index, contains("export 'status.dart';"));
      expect(index, isNot(contains("export 'index.dart';")));
    });

    test(
      'a plain enum without wire values imports no json annotation',
      () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
          const EnumConfig(
            name: 'Plain',
            outputDir: 'lib/enums',
            values: ['a', 'b'],
            dryRun: true,
          ),
        );

        expect(result.isSuccess, isTrue, reason: result.error);
        expect(result.content, isNot(contains('json_annotation')));
        expect(result.content, isNot(contains('@JsonValue')));
      },
    );

    test('createEnum dry run writes nothing', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
        EnumConfig(
          name: 'Quiet',
          outputDir: tmp.path,
          values: const ['only'],
          dryRun: true,
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(Directory(p.join(tmp.path, 'enums')).existsSync(), isFalse);
    });

    test('addFields reports a missing entity and honors dry run', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      final missing = await creator.addFields(
        'Nope',
        const [],
        outputDir: tmp.path,
      );
      expect(missing.isSuccess, isFalse);
      expect(missing.error, contains('Entity not found at'));

      final dir = Directory(p.join(tmp.path, 'todo'))
        ..createSync(recursive: true);
      final file = File(p.join(dir.path, 'todo.dart'))
        ..writeAsStringSync('abstract class \$Todo {\n  String get id;\n}\n');
      final dry = await creator.addFields(
        'Todo',
        const [FieldDefinition(name: 'title', type: 'String')],
        outputDir: tmp.path,
        dryRun: true,
      );
      expect(dry.isSuccess, isTrue, reason: dry.error);
      expect(dry.content, contains('String get title;'));
      expect(await file.readAsString(), isNot(contains('title')));
    });

    test('addFields normalizes the entity name to its file', () async {
      final dir = Directory(p.join(tmp.path, 'my_item'))
        ..createSync(recursive: true);
      File(
        p.join(dir.path, 'my_item.dart'),
      ).writeAsStringSync('abstract class \$MyItem {\n  String get id;\n}\n');

      final result = await EntityCreator(
        baseOutputDir: tmp.path,
      ).addFields(r'$my_item', const [FieldDefinition(name: 'n', type: 'int')]);
      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.className, 'MyItem');
    });

    test('addFields accepts an extends clause and an empty class', () async {
      final creator = EntityCreator(baseOutputDir: tmp.path);
      final adminDir = Directory(p.join(tmp.path, 'admin'))
        ..createSync(recursive: true);
      File(p.join(adminDir.path, 'admin.dart')).writeAsStringSync(
        'abstract class \$Admin implements \$User {\n  String get id;\n}\n',
      );
      final admin = await creator.addFields('Admin', const [
        FieldDefinition(name: 'level', type: 'int'),
      ]);
      expect(admin.isSuccess, isTrue, reason: admin.error);
      expect(admin.content, contains('int get level;'));

      final emptyDir = Directory(p.join(tmp.path, 'empty'))
        ..createSync(recursive: true);
      File(p.join(emptyDir.path, 'empty.dart'))
          .writeAsStringSync('abstract class \$Empty {\n}\n');
      final empty = await creator.addFields('Empty', const [
        FieldDefinition(name: 'first', type: 'String'),
      ]);
      expect(empty.isSuccess, isTrue, reason: empty.error);
      expect(empty.content, contains('String get first;'));
    });

    test('addFields fails when the class declaration is missing', () async {
      final dir = Directory(p.join(tmp.path, 'broken'))
        ..createSync(recursive: true);
      File(p.join(dir.path, 'broken.dart'))
          .writeAsStringSync('// no class here\n');

      final result = await EntityCreator(baseOutputDir: tmp.path)
          .addFields('Broken', const [FieldDefinition(name: 'x', type: 'int')]);
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Could not find class definition'));
    });

    test('generateSubtypeFiles looks fields up by raw name', () async {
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

    test('generateSubtypeFiles honors the parent dry run', () async {
      final results = await EntityCreator(baseOutputDir: tmp.path)
          .generateSubtypeFiles(
            EntityConfig(
              name: 'Shape',
              outputDir: tmp.path,
              isSealed: true,
              explicitSubtypes: const ['Circle'],
              dryRun: true,
            ),
            const {},
          );

      expect(results.single.className, 'Circle');
      expect(File(results.single.filePath).existsSync(), isFalse);
    });

    test('generateInlineSubtypes formats each explicit subtype', () async {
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
      expect(results.last.content, isNot(contains('radius')));
      expect(results.first.filePath, isEmpty);
    });
  });
}
