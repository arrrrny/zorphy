import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/zorphy.dart';

import '../support/unclaimed_path.dart';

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
      // #1767: a re-export barrel carries no named library declaration — a
      // named one is flagged unnecessary_library_name (Dart 3.13+).
      expect(source, isNot(contains('library enums;')));
      expect(source, isNot(contains(RegExp(r'^library ', multiLine: true))));
      expect(source, contains("export 'alpha.dart';"));
      expect(source, contains("export 'zebra.dart';"));
      expect(
        source.indexOf("export 'alpha.dart';"),
        lessThan(source.indexOf("export 'zebra.dart';")),
      );
      expect(parseString(content: source).errors, isEmpty);
    });

    test(
      'enum barrel emits no named library declaration (unnecessary_library_name)',
      () async {
        final creator = EntityCreator(baseOutputDir: tmp.path);
        final result = await creator.createEnum(
          EnumConfig(name: 'Zebra', values: ['Z'], outputDir: tmp.path),
        );
        expect(result.isSuccess, isTrue, reason: result.error);

        final barrel =
            await File(p.join(tmp.path, 'enums', 'index.dart')).readAsString();
        // A re-export barrel needs no library directive; a named one is flagged
        // by the unnecessary_library_name lint (Dart 3.13+) — issue #1767.
        expect(barrel, isNot(contains('library enums;')));
        expect(barrel, isNot(contains(RegExp(r'^library ', multiLine: true))));
        expect(parseString(content: barrel).errors, isEmpty);
      },
    );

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
        expect(result.content, contains(r"@ZorphyField(wireName: 'a\'b')"));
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

    test('a plus in an index component is rejected as an identifier', () async {
      final result = await EntityCreator(baseOutputDir: tmp.path).create(
        EntityConfig(
          name: 'Listing',
          outputDir: tmp.path,
          principalKey: 'id',
          indexes: const [
            IndexDefinition(['id+']),
          ],
          fields: const [FieldDefinition(name: 'id', type: 'String')],
        ),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Invalid index component: id+'));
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
      // #1455: the dead @JsonValue emission is gone — the boundary codec
      // addresses enum values by their Dart member (.name), so no
      // json_annotation import and no @JsonValue annotation is emitted, even
      // for member:wire inputs.
      expect(result.content, isNot(contains('json_annotation')));
      expect(result.content, contains('enum Status {'));
      expect(result.content, contains('inactive'));
      expect(result.content, contains('as_'));
      expect(result.content, isNot(contains('@JsonValue')));

      final index = await File(p.join(tmp.path, 'enums', 'index.dart'))
          .readAsString();
      expect(index, contains("export 'status.dart';"));
      expect(index, isNot(contains("export 'index.dart';")));
    });

    test(
      'a plain enum without wire values imports no json annotation',
      () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
          EnumConfig(
            name: 'Plain',
            outputDir: tmp.path,
            values: const ['a', 'b'],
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

    group('path and file-shape edges', () {
      test('the default output dir is the entities tree', () {
        expect(EntityCreator().baseOutputDir, 'lib/src/domain/entities');
        expect(EntityCreator(baseOutputDir: 'custom').baseOutputDir, 'custom');
        expect(
          EntityCreator.packageRelativeOutputDir(null),
          'lib/src/domain/entities',
        );
      });

      test('an absolute dir resolves against its package root', () {
        final pkg = Directory(p.join(tmp.path, 'pkg'))
          ..createSync(recursive: true);
        File(p.join(pkg.path, 'pubspec.yaml')).writeAsStringSync('name: pkg\n');
        final out = p.join(pkg.path, 'src', 'domain');
        expect(EntityCreator.packageRelativeOutputDir(out), 'src/domain');
        // The same dir spelled with Windows separators resolves identically.
        expect(
          EntityCreator.packageRelativeOutputDir(out.replaceAll('/', r'\')),
          'src/domain',
        );

        final pkg2 = Directory(p.join(tmp.path, 'pkg2'))
          ..createSync(recursive: true);
        File(p.join(pkg2.path, 'pubspec.yaml')).writeAsStringSync('name: p2\n');
        expect(
          EntityCreator.packageRelativeOutputDir(p.join(pkg2.path, 'src')),
          'src',
        );
      });

      test('a dir no package claims rebases at its last lib segment', () {
        final loose = unclaimedPath('loose/lib/src');
        expect(EntityCreator.packageRelativeOutputDir(loose), 'lib/src');
        // No lib segment at all: nothing to rebase against.
        expect(
          EntityCreator.packageRelativeOutputDir(unclaimedPath('loose')),
          isEmpty,
        );
      });

      test('a drive path is normalized but a non-drive path passes raw', () {
        // A drive-letter prefix counts as absolute-ish: the path is
        // normalized before probing for the package root.
        expect(EntityCreator.packageRelativeOutputDir('C:/../x'), 'x');
        expect(EntityCreator.packageRelativeOutputDir('B:/../x'), 'x');
        // Second char is not a drive letter: the path is returned verbatim.
        expect(EntityCreator.packageRelativeOutputDir('+:/../x'), '+:/../x');
      });

      test('the enum barrel lists only dart files', () async {
        final enums = Directory(p.join(tmp.path, 'enums'))
          ..createSync(recursive: true);
        File(p.join(enums.path, 'notes.txt')).writeAsStringSync('x');
        Directory(p.join(enums.path, 'nested.dart')).createSync();

        final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
          EnumConfig(name: 'Alpha', values: ['A'], outputDir: tmp.path),
        );
        expect(result.isSuccess, isTrue, reason: result.error);

        final barrel = await File(p.join(enums.path, 'index.dart'))
            .readAsString();
        expect(barrel, contains("export 'alpha.dart';"));
        expect(barrel, isNot(contains('notes')));
        expect(barrel, isNot(contains('nested')));
      });

      test('an emitted enum carries the generated header', () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).createEnum(
          EnumConfig(name: 'Alpha', values: ['A'], outputDir: tmp.path),
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        final source = await File(p.join(tmp.path, 'enums', 'alpha.dart'))
            .readAsString();
        expect(source, contains('// Auto-generated by Zorphy'));
      });

      test('addFields inserts after the last getter', () async {
        await EntityCreator(baseOutputDir: tmp.path)
            .create(EntityConfig(name: 'Widget', outputDir: tmp.path));
        final result = await EntityCreator(baseOutputDir: tmp.path).addFields(
          'Widget',
          [const FieldDefinition(name: 'first', type: 'int')],
        );
        expect(result.isSuccess, isTrue, reason: result.error);

        final again = await EntityCreator(baseOutputDir: tmp.path).addFields(
          'Widget',
          [const FieldDefinition(name: 'second', type: 'int')],
        );
        expect(again.isSuccess, isTrue, reason: again.error);
        expect(
          again.content.indexOf('get first'),
          lessThan(again.content.indexOf('get second')),
        );
      });

      test(
        'addFields keeps existing getters before the inserted fields',
        () async {
          final dir = Directory(p.join(tmp.path, 'kept'))
            ..createSync(recursive: true);
          File(
            p.join(dir.path, 'kept.dart'),
          ).writeAsStringSync('abstract class \$Kept {\n  String get id;\n}\n');
          final result = await EntityCreator(baseOutputDir: tmp.path).addFields(
            'Kept',
            [const FieldDefinition(name: 'title', type: 'String')],
          );
          expect(result.isSuccess, isTrue, reason: result.error);
          expect(
            result.content.indexOf('get id'),
            lessThan(result.content.indexOf('get title')),
          );
        },
      );

      test(
        'addFields falls into the class brace when no getter exists',
        () async {
          final file = File(p.join(tmp.path, 'widget', 'widget.dart'));
          await file.parent.create(recursive: true);
          await file.writeAsString(
            'abstract class \$Widget {\n  void run() {}\n}\n',
          );
          final result = await EntityCreator(baseOutputDir: tmp.path).addFields(
            'Widget',
            [const FieldDefinition(name: 'count', type: 'int')],
          );
          expect(result.isSuccess, isTrue, reason: result.error);
          // The field lands at the END of the class body, after the existing
          // member — issue #1456 replaces the regex "insert at the top when
          // no getter exists" anchor with an AST end-of-body insertion, so
          // new fields accumulate in order instead of jumping to the top.
          expect(
            result.content.indexOf('void run() {'),
            lessThan(result.content.indexOf('get count')),
          );
          expect(parseString(content: result.content).errors, isEmpty);
        },
      );

      test('subtypes are only generated when the flag is on', () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).create(
          EntityConfig(
            name: 'Shape',
            outputDir: tmp.path,
            isSealed: true,
            explicitSubtypes: const ['Circle', 'Square'],
            variants: const [UnionVariantDefinition(name: 'Circle')],
            fields: const [FieldDefinition(name: 'kind', type: 'String')],
          ),
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        expect(
          File(p.join(tmp.path, 'circle', 'circle.dart')).existsSync(),
          isFalse,
        );
      });

      test('an intent with replaySafe is accepted', () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).create(
          const EntityConfig(
            name: 'Click',
            archetype: ZorphyArchetype.intent,
            replaySafe: true,
          ),
        );
        expect(result.isSuccess, isTrue, reason: result.error);
      });

      test('a missing principal key names the flag in its error', () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).create(
          const EntityConfig(
            name: 'Order',
            archetype: ZorphyArchetype.entity,
            principalKey: ' , ',
          ),
        );
        expect(result.isSuccess, isFalse);
        expect(
          result.error,
          contains(
            '(e.g. --principal-key id, or --principal-key sellerId,sku).',
          ),
        );
      });

      test('parseSubtypeSpec splits at the first colon only', () {
        expect(EntityCreator.parseSubtypeSpec('Product:urn:product'), (
          name: 'Product',
          wireValue: 'urn:product',
        ));
        expect(EntityCreator.parseSubtypeSpec('Circle'), (
          name: 'Circle',
          wireValue: null,
        ));
        // A leading colon is still a separator: empty name, trailing wire.
        expect(EntityCreator.parseSubtypeSpec(':x'), (
          name: '',
          wireValue: 'x',
        ));
      });

      test('a subtype does not import itself', () async {
        Directory(p.join(tmp.path, 'square')).createSync(recursive: true);
        final results = await EntityCreator(baseOutputDir: tmp.path)
            .generateSubtypeFiles(
              EntityConfig(
                name: 'Shape',
                outputDir: tmp.path,
                isSealed: true,
                explicitSubtypes: const ['Square'],
              ),
              const {
                'Square': [FieldDefinition(name: 'self', type: 'Square')],
              },
            );
        expect(
          results.single.content,
          isNot(contains("import '../square/square.dart';")),
        );
      });

      test('a principal key component must be an identifier', () async {
        final result = await EntityCreator(baseOutputDir: tmp.path).create(
          const EntityConfig(
            name: 'Order',
            archetype: ZorphyArchetype.entity,
            principalKey: 'seller+id',
          ),
        );
        expect(result.isSuccess, isFalse);
        expect(result.error, contains('seller+id'));
      });

      test(
        'a dollar-prefixed subtype still finds its raw-name fields',
        () async {
          final results = await EntityCreator(baseOutputDir: tmp.path)
              .generateSubtypeFiles(
                EntityConfig(
                  name: 'Shape',
                  outputDir: p.join(tmp.path, 'shape'),
                  isSealed: true,
                  explicitSubtypes: const [r'$Circle'],
                ),
                const {
                  'Circle': [FieldDefinition(name: 'radius', type: 'double')],
                },
              );
          expect(results.single.content, contains('double get radius;'));
        },
      );

      test('a dashed entity name formats and resolves to its file', () async {
        await EntityCreator(baseOutputDir: tmp.path)
            .create(EntityConfig(name: 'FooBar', outputDir: tmp.path));
        final result = await EntityCreator(baseOutputDir: tmp.path).addFields(
          'foo-bar',
          [const FieldDefinition(name: 'count', type: 'int')],
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        expect(result.className, 'FooBar');
        expect(result.content, contains('int get count;'));
      });
    });
  });
}
