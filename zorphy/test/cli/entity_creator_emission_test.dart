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
  });
}
