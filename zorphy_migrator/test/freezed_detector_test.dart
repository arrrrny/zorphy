import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/freezed_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

final _fixtures = p.join(Directory.current.path, 'test', 'fixtures');

Future<List<FreezedClassModel>> detect(String fixture) =>
    FreezedDetector().detect([p.join(_fixtures, fixture, 'input.dart')]);

Future<FreezedClassModel> detectOne(String fixture) async {
  final models = await detect(fixture);
  expect(models, isNotEmpty, reason: 'no freezed class detected in $fixture');
  return models.first;
}

void main() {
  group('FreezedDetector — freezed options', () {
    test('`@Freezed(toJson: true)` is recorded as hasToJson', () async {
      final model = await detectOne('tojson');

      expect(model.name, 'Payload');
      expect(model.hasToJson, isTrue);
      expect(model.hasFromJson, isFalse);
      expect(model.fields.map((f) => f.name), ['body']);
      expect(model.fields.single.isRequired, isTrue);
      expect(model.fields.single.type, 'String');
    });

    test('a plain `@freezed` class carries neither wire toggle', () async {
      final model = await detectOne('simple_class');

      expect(model.hasToJson, isFalse);
      expect(model.hasFromJson, isFalse);
      expect(model.isUnfreezed, isFalse);
      expect(model.dialect, ModelDialect.freezed);
      expect(model.isMigratable, isTrue);
    });
  });

  group('FreezedDetector — what it refuses to convert silently', () {
    test(
      'a getter in the class body is a `custom getter` manual item',
      () async {
        final model = await detectOne('custom_getter');

        expect(model.isMigratable, isFalse);
        expect(model.manualItems, hasLength(1));
        final item = model.manualItems.single;
        expect(item.construct, 'Tag.isBlank');
        expect(item.reason, contains('custom getter'));
        expect(item.line, greaterThan(0));
      },
    );

    test(
      'a method in the class body is a `custom method` manual item',
      () async {
        final model = await detectOne('custom_method');

        expect(model.manualItems.single.construct, 'Money.format');
        expect(model.manualItems.single.reason, contains('custom method'));
      },
    );

    test('a named non-factory constructor names its constructor', () async {
      final model = await detectOne('named_ctor');

      final item = model.manualItems.single;
      expect(item.construct, 'Money.free');
      expect(item.reason, contains('non-factory constructor'));
    });

    test('an UNNAMED non-factory constructor is spelled `(unnamed)`', () async {
      final model = await detectOne('unnamed_ctor');

      final item = model.manualItems.single;
      expect(item.construct, 'Money.(unnamed)');
      expect(item.reason, contains('non-factory constructor'));
    });

    test(
      'a `@Default` that references its own field is a manual item',
      () async {
        final model = await detectOne('self_ref_default');

        final item = model.manualItems.single;
        expect(item.construct, 'repeat');
        expect(item.reason, contains('references its own field'));
        // The field itself is still detected, default expression and all.
        expect(model.fields.single.name, 'repeat');
        expect(model.fields.single.defaultExpression, 'repeat');
      },
    );
  });

  group('FreezedDetector — input handling', () {
    test('an empty file list is answered without analysis', () async {
      expect(await FreezedDetector().detect(const []), isEmpty);
    });
  });

  group('FreezedDetector — union variants', () {
    test('every redirecting factory is a variant, not a field', () async {
      final model = await detectOne('union');

      expect(model.variants.map((v) => v.factoryName), ['ok', 'err']);
      expect(model.variants.map((v) => v.className), ['Ok', 'Err']);
      expect(model.fields, isEmpty);
      expect(model.isUnion, isTrue);

      final err = model.variants.last;
      expect(err.fields.map((f) => f.name), ['message', 'code']);
      expect(err.fields.map((f) => f.type), ['String', 'int?']);
      // Positional parameters are required even when nullable.
      expect(err.fields.map((f) => f.isRequired), [true, true]);
    });
  });

  group('FreezedDetector — wire and default annotations', () {
    test(
      'a fromJson factory sets hasFromJson and contributes no field',
      () async {
        final model = await detectOne('json_key');

        expect(model.hasFromJson, isTrue);
        expect(model.fields.map((f) => f.name), ['id', 'createdAt']);
        expect(model.fields.last.jsonKeyAnnotations, [
          "@JsonKey(name: 'created_at')",
        ]);
        expect(model.fields.first.jsonKeyAnnotations, isEmpty);
      },
    );

    test('a @Default that names no field is carried, not manual', () async {
      final model = await detectOne('default_value');

      expect(model.manualItems, isEmpty);
      expect(model.fields.map((f) => f.name), ['id', 'loginCount']);
      expect(model.fields.map((f) => f.defaultExpression), [null, '0']);
      // The default lives on the field; the emitted constructor carries it
      // (never a dead @JsonKey(defaultValue:)). A bare @JsonKey(name: ...)
      // is preserved verbatim.
      expect(model.fields.last.jsonKeyAnnotations, isEmpty);
    });

    group('FreezedDetector — @Assert / @JsonConverter become manual items', () {
      test(
        'a field-level @Assert is a manual item (not silently dropped)',
        () async {
          final model = await detectOne('assert_field');

          expect(model.isMigratable, isFalse);
          expect(
            model.manualItems.any((m) => m.construct == 'loginCount'),
            isTrue,
            reason: 'the @Assert field must be a manual item',
          );
        },
      );

      test('a field-level @JsonConverter is a manual item', () async {
        final model = await detectOne('json_converter_field');

        expect(model.isMigratable, isFalse);
        expect(
          model.manualItems.any((m) => m.construct == 'cents'),
          isTrue,
          reason: 'the @JsonConverter field must be a manual item',
        );
      });
    });

    test('generic type parameters and their field types are carried', () async {
      final model = await detectOne('generics');

      expect(model.typeParameters, ['T']);
      expect(model.fields.map((f) => f.type), ['T', 'List<T>?']);
    });
  });

  group('FreezedDetector — unfreezed is reported, never migrated', () {
    test('@unfreezed is flagged with a manual item', () async {
      final model = await detectOne('unfreezed');

      expect(model.isUnfreezed, isTrue);
      expect(model.isMigratable, isFalse);
      expect(model.manualItems, hasLength(1));
      final item = model.manualItems.single;
      expect(item.construct, 'MutableCounter');
      expect(item.reason, contains('immutable-first'));
      // The data fields are still read: the report describes what would
      // have been migrated, even though it refuses to migrate it.
      expect(model.fields.single.name, 'count');
      expect(model.fields.single.type, 'int');
    });
  });

  group('FreezedDetector — preserved source', () {
    test('the class doc comment is captured verbatim', () async {
      final model = await detectOne('doc_capture');

      expect(model.docComment, '///- A stored user.\n/// Holds an id.');
    });

    test('a doc-less class has no doc comment', () async {
      final model = await detectOne('simple_class');

      expect(model.docComment, isNull);
    });

    test('the detected span covers exactly the class declaration', () async {
      final source = File(p.join(_fixtures, 'simple_class', 'input.dart'))
          .readAsStringSync();
      final model = await detectOne('simple_class');

      // The span starts at the declaration's metadata, so replacing it also
      // drops the `@freezed` annotation from the rewritten file.
      expect(
        source.substring(model.spanStart, model.spanEnd),
        startsWith('@freezed\nclass User with _\$User {'),
      );
      expect(source.substring(model.spanStart, model.spanEnd), endsWith('}'));
    });

    test('every detected model carries its own file path and span', () async {
      final models = await detect('simple_class');

      expect(models, hasLength(1));
      expect(models.single.filePath, endsWith('simple_class/input.dart'));
      expect(models.single.spanEnd, greaterThan(models.single.spanStart));
    });

    test(
      'a v3 generative class merges its body fields into the data fields',
      () async {
        final model = await detectOne('generative_body');
        // The body `final` fields are collected and merged (the
        // `fields.isEmpty && bodyFields.isNotEmpty` branch), not dropped.
        expect(model.isMigratable, isTrue);
        expect(model.fields.map((f) => f.name), containsAll(['name', 'age']));
      },
    );

    test(
      'a hybrid class merges non-duplicate body fields and captures field docs',
      () async {
        final model = await detectOne('hybrid_body_doc');
        // The factory provides `id` and `name`; the body adds `stock` and
        // `archived` (neither duplicates a factory field), so the else-branch
        // dedup loop adds them.
        expect(model.isMigratable, isTrue);
        expect(model.fields.map((f) => f.name), containsAll([
          'id',
          'name',
          'stock',
          'archived',
        ]));
        // Field-level doc comments are captured for body fields.
        final stockField = model.fields.firstWhere((f) => f.name == 'stock');
        expect(stockField.docComment, contains('stock count'));
        final archivedField =
            model.fields.firstWhere((f) => f.name == 'archived');
        expect(archivedField.docComment, contains('archived'));
      },
    );

    test(
      'a class-level @JsonConverter becomes a manual item (never dropped)',
      () async {
        final model = await detectOne('class_jsonconverter');
        expect(model.isMigratable, isFalse);
        expect(
          model.manualItems.any((m) => m.construct == 'Money'),
          isTrue,
          reason: 'the class-level @JsonConverter must be a manual item',
        );
      },
    );

    group('field doc comments and the merge-if-missing branch', () {
      test('a body field doc comment is captured on the field', () async {
        // FreezedDetector 103-105: the field's documentationComment is joined
        // onto the FreezedField. A doc-commented body field is what executes
        // the `.tokens.map().join()` path.
        final model = await detectOne('field_doc');
        final byName = {for (final f in model.fields) f.name: f};
        expect(byName['name']!.docComment, contains('documented body name'));
        expect(byName['age']!.docComment, contains('documented body age'));
      });
    });
  });
}
