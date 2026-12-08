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
  });
}
