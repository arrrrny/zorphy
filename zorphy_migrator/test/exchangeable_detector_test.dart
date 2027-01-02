import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/exchangeable_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

final _fixtures = p.join(Directory.current.path, 'test', 'fixtures');

Future<List<FreezedClassModel>> detect(String fixture) =>
    ExchangeableDetector().detect([p.join(_fixtures, fixture, 'input.dart')]);

Future<FreezedClassModel> detectOne(String fixture) async {
  final models = await detect(fixture);
  expect(
    models,
    isNotEmpty,
    reason:
        'no exchangeable class detected in '
        '$fixture',
  );
  return models.first;
}

void main() {
  group('ExchangeableDetector — input handling', () {
    test('an empty file list is answered without analysis', () async {
      expect(await ExchangeableDetector().detect(const []), isEmpty);
    });
  });

  group('ExchangeableDetector — object models', () {
    test('every annotated class is detected with its stripped name', () async {
      final models = await detect('exchangeable_object');

      expect(models.map((m) => m.name), ['NavigationAction', 'URLRequest']);
      expect(
        models.map((m) => m.dialect),
        everyElement(ModelDialect.exchangeableObject),
      );
      expect(models.every((m) => m.isMigratable), isTrue);
      // A value object has nothing to deserialize: fromJson is generated,
      // toJson is not (the archived dialect only generated fromMap).
      expect(models.every((m) => m.hasFromJson), isTrue);
      expect(models.every((m) => m.hasToJson), isFalse);
    });

    test(
      'constructor parameters become fields with types and defaults',
      () async {
        final model = await detectOne('exchangeable_object');

        expect(model.fields.map((f) => f.name), [
          'request',
          'isForMainFrame',
          'hasGesture',
          'title',
        ]);
        expect(model.fields.map((f) => f.type), [
          'URLRequest_',
          'bool',
          'bool?',
          'String?',
        ]);
        expect(model.fields.map((f) => f.isRequired), [
          true,
          true,
          false,
          false,
        ]);
        expect(model.fields.map((f) => f.defaultExpression), [
          null,
          null,
          null,
          "'default-title'",
        ]);
        // Field docs travel with the field onto the getter.
        expect(model.fields.last.docComment, contains('title of the document'));
        // A foreign member annotation (@SupportedPlatforms) is not a custom
        // exchangeable surface: it neither blocks nor is recorded.
        expect(model.manualItems, isEmpty);
        expect(model.informationalItems, isEmpty);
      },
    );

    test('the class-level doc comment is captured verbatim', () async {
      final model = await detectOne('exchangeable_class_doc');

      expect(model.docComment, contains('customer record exchanged'));
      expect(model.docComment, contains('identity and contact details'));
      // Field docs are also captured.
      final idField = model.fields.firstWhere((f) => f.name == 'id');
      expect(idField.docComment, contains('unique customer identifier'));
    });

    test(
      'an empty @ExchangeableObjectConstructor body is convertible',
      () async {
        final model = await detectOne('exchangeable_object_empty_ctor');

        expect(model.isMigratable, isTrue);
        expect(model.manualItems, isEmpty);
        expect(model.fields.map((f) => f.name), [
          'templateImage',
          'extensionIdentifier',
        ]);
      },
    );

    test(
      'an assert-only constructor body is dropped as informational',
      () async {
        final model = await detectOne('exchangeable_object_assert_body');

        expect(model.isMigratable, isTrue);
        expect(model.manualItems, isEmpty);
        expect(model.informationalItems, hasLength(1));
        expect(
          model.informationalItems.single.reason,
          contains('assert-only constructor body dropped — dev-time invariant'),
        );
        expect(model.fields.single.name, 'name');
      },
    );

    test('constructor initializers block the conversion as manual', () async {
      final model = await detectOne('exchangeable_object_ctor_initializers');

      expect(model.isMigratable, isFalse);
      // Two items: the constructor itself, and the field it can no longer
      // account for because the constructor was skipped.
      expect(model.manualItems, hasLength(2));
      final reasons = model.manualItems.map((m) => m.reason).toList();
      expect(
        reasons.any((r) => r.contains('non-empty body or initializers')),
        isTrue,
      );
      expect(
        reasons.any((r) => r.contains('not a constructor parameter')),
        isTrue,
      );
    });
  });

  group('ExchangeableDetector — static factories', () {
    test(
      'a factory returning the class type is preserved, not manual',
      () async {
        final model = await detectOne('exchangeable_object_static_factory');

        expect(model.manualItems, isEmpty);
        expect(model.staticMethods, hasLength(2));
        expect(model.informationalItems, hasLength(2));
        expect(
          model.informationalItems.every(
            (i) =>
                i.reason.contains('static factory returning') &&
                i.reason.contains('re-emits it'),
          ),
          isTrue,
        );
      },
    );

    test('a static getter and annotated factory are preserved too', () async {
      final model = await detectOne('exchangeable_object_static_factory_edge');

      expect(model.staticMethods, hasLength(3));
      expect(model.informationalItems, hasLength(3));
      expect(model.manualItems, isEmpty);
    });

    test(
      'the preserved source keeps generics, metadata and comments',
      () async {
        final model = await detectOne(
          'exchangeable_object_static_factory_generic',
        );

        expect(model.staticMethods, hasLength(2));
        final make = model.staticMethods.firstWhere((s) => s.contains('make'));
        expect(make, contains('make<T>'));
        expect(make, contains("@Deprecated('use value')"));
        expect(make, contains('// a line comment inside the preserved body'));
        expect(
          make,
          contains('/* a block comment inside the preserved body */'),
        );
        expect(model.manualItems, isEmpty);
      },
    );

    test('the detector preserves the factory source verbatim', () async {
      final model = await detectOne(
        'exchangeable_object_static_factory_preserve',
      );

      // The detector captures the member verbatim (re-pointing the codegen
      // `_` suffix is the renderer's job): signature, doc comment and the
      // string literal all keep the original text.
      final source = model.staticMethods.single;
      expect(source, contains('static AndroidResource_ id('));
      expect(source, contains("'tag: AndroidResource_'"));
      expect(source, contains('preserving the old name in this comment'));
    });

    test('a documented factory keeps its doc comment', () async {
      final model = await detectOne('exchangeable_object_static_factory_doc');

      final source = model.staticMethods.single;
      expect(source, contains('/// Creates an AndroidResource of type id.'));
    });
  });

  group('ExchangeableDetector — enum models', () {
    test('const members keep declaration order and their docs', () async {
      final models = await detect('exchangeable_enum');
      final navigation = models.firstWhere((m) => m.name == 'NavigationType');

      expect(navigation.dialect, ModelDialect.exchangeableEnum);
      expect(navigation.enumMembers, ['LINK_ACTIVATED', 'FORM_SUBMITTED']);
      expect(
        navigation.enumMemberDocs.first,
        contains('A link with an href attribute'),
      );
      expect(navigation.enumMemberDocs.last, contains('A form was submitted'));
      // String wire values equal the member names: nothing to report.
      expect(navigation.informationalItems, isEmpty);
      expect(navigation.manualItems, isEmpty);
    });

    test(
      'int wire values that are sequential 0..n-1 carry no warning',
      () async {
        final models = await detect('exchangeable_enum');
        final jsAlert = models.firstWhere(
          (m) => m.name == 'JsAlertResponseAction',
        );

        expect(jsAlert.enumMembers, ['CONFIRM']);
        expect(jsAlert.informationalItems, isEmpty);
      },
    );

    test(
      'non-sequential int wire values are reported as informational',
      () async {
        final models = await detect('exchangeable_enum');
        final network = models.firstWhere(
          (m) => m.name == 'URLRequestNetworkServiceType',
        );

        expect(network.enumMembers, ['DEFAULT', 'VIDEO', 'BACKGROUND']);
        expect(network.informationalItems, hasLength(1));
        final reason = network.informationalItems.single.reason;
        expect(reason, contains('0, 2, 3'));
        expect(reason, contains('not sequential'));
        expect(reason, contains('0..n-1'));
        expect(reason, contains('int-wire glue by hand'));
        // Informational only: the enum still converts.
        expect(network.isMigratable, isTrue);
      },
    );
  });

  group('ExchangeableDetector — mutation-pinned edges', () {
    test('a member that is not a static factory stays manual', () async {
      final model = await detectOne('exchangeable_object_custom_member');

      // `copy` returns the class type but is not static; `describe` is static
      // but returns String. Neither is a preserved factory.
      expect(model.staticMethods, isEmpty);
      expect(model.informationalItems, isEmpty);
      expect(model.manualItems, hasLength(3));
      final reasons = model.manualItems.map((m) => m.reason).toList();
      expect(
        reasons.where((r) => r.contains('custom method in class body')),
        hasLength(2),
      );
      expect(
        reasons.any((r) => r.contains('body — never silently dropped')),
        isTrue,
      );
      expect(
        reasons.any(
          (r) =>
              r.contains('custom @ExchangeableObjectMethod/') &&
              r.contains('@ExchangeableObjectProperty member'),
        ),
        isTrue,
      );
    });

    test('string wire values are compared against the member name', () async {
      final models = await detect('exchangeable_enum_wire');
      final mode = models.single;

      expect(mode.enumMembers, ['ALPHA', 'BETA', 'GAMMA']);
      expect(mode.informationalItems, hasLength(1));
      final item = mode.informationalItems.single;
      expect(item.reason, contains('"other"'));
      expect(item.reason, contains('string-wire glue by hand'));
      // Informational only: the enum still converts.
      expect(mode.isMigratable, isTrue);
    });

    test('an exchangeable class doc comment is captured (118-119)',
        () async {
      // ExchangeableDetector 117-119: the class documentationComment is
      // joined into the model's docComment.
      final model = await detectOne('exchangeable_doc');
      expect(model.dialect, ModelDialect.exchangeableObject);
      expect(model.docComment, contains('documented value object'));
    });
  });
}
