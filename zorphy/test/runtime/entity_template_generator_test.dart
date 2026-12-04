import 'package:test/test.dart';
import 'package:zorphy/src/cli/generators/entity_template_generator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

void main() {
  group('escapeDartStringLiteral', () {
    test('escapes backslash first', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral(r'a\b'), r'a\\b');
    });

    test('escapes single quote', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral("it's"), r"it\'s");
    });

    test('escapes double quote', () {
      expect(
        EntityTemplateGenerator.escapeDartStringLiteral('say "hi"'),
        r'say \"hi\"',
      );
    });

    test('escapes dollar sign', () {
      expect(
        EntityTemplateGenerator.escapeDartStringLiteral(r'$var'),
        r'\$var',
      );
    });

    test('escapes newline', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral('a\nb'), r'a\nb');
    });

    test('escapes carriage return', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral('a\rb'), r'a\rb');
    });

    test('escapes tab', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral('a\tb'), r'a\tb');
    });

    test('leaves plain string unchanged', () {
      expect(EntityTemplateGenerator.escapeDartStringLiteral('hello'), 'hello');
    });
  });

  group('sharedPartUri', () {
    test('returns snakeName with .g.dart extension', () {
      final uri = EntityTemplateGenerator.sharedPartUri(
        const EntityConfig(name: 'TodoItem'),
      );
      expect(uri, 'todo_item.g.dart');
    });
  });

  group('generate — archetype annotations', () {
    test('entity archetype emits @ZorphyEntity with principalKey', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'User'),
        const [],
      );
      expect(source, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('value archetype emits @ZorphyValue', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Money', kind: ZorphyKind.valueObject),
        const [],
      );
      expect(source, contains('@ZorphyValue()'));
    });

    test('union archetype emits @ZorphyUnion', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Result', isSealed: true),
        const [],
      );
      expect(source, contains('@ZorphyUnion()'));
    });

    test('state archetype emits @ZorphyState', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Counter', archetype: ZorphyArchetype.state),
        const [],
      );
      expect(source, contains('@ZorphyState()'));
    });

    test('intent archetype with replaySafe emits @ZorphyIntent', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Increment',
          archetype: ZorphyArchetype.intent,
          replaySafe: true,
        ),
        const [],
      );
      expect(source, contains('ZorphyIntent('));
      expect(source, contains('replaySafe: true'));
    });

    test('intent archetype without replaySafe throws', () {
      expect(
        () => EntityTemplateGenerator.generate(
          const EntityConfig(name: 'Bad', archetype: ZorphyArchetype.intent),
          const [],
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('custom principalKey is used in annotation and auto-id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Doc', principalKey: 'uid'),
        const [],
      );
      expect(source, contains('@ZorphyEntity(principalKey: #uid)'));
      expect(source, contains('String get uid;'));
    });
  });

  group('generate — identity field', () {
    test('root entity with no fields declares id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        const [],
      );
      expect(source, contains('String get id;'));
    });

    test('root entity with id field does not duplicate', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Todo',
          fields: [
            FieldDefinition(name: 'id', type: 'String'),
            FieldDefinition(name: 'title', type: 'String'),
          ],
        ),
        const [],
      );
      final idCount = RegExp(r'String get id;').allMatches(source).length;
      expect(idCount, 1);
    });

    test('value object declares no id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Money', kind: ZorphyKind.valueObject),
        const [],
      );
      expect(source, isNot(contains('String get id;')));
    });

    test('entity with extendsInterface does not declare id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: r'$User'),
        const [],
      );
      expect(source, contains(r'implements $User'));
      expect(source, isNot(contains('String get id;')));
    });

    test('principalKey matching a declared field does not prepend auto-id', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Doc',
          principalKey: 'uid',
          fields: [FieldDefinition(name: 'uid', type: 'String')],
        ),
        const [],
      );
      final uidCount = RegExp(r'String get uid;').allMatches(source).length;
      expect(uidCount, 1);
    });
  });

  group('generate — field getters', () {
    test('emits typed getter for each field', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          kind: ZorphyKind.valueObject,
          fields: [
            FieldDefinition(name: 'width', type: 'double'),
            FieldDefinition(name: 'height', type: 'double', nullable: true),
          ],
        ),
        const [],
      );
      expect(source, contains('double get width;'));
      expect(source, contains('double? get height;'));
    });

    test('emits @JsonKey when jsonName differs from name', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          kind: ZorphyKind.valueObject,
          fields: [
            FieldDefinition(name: 'width', type: 'double', jsonName: 'w'),
          ],
        ),
        const [],
      );
      expect(source, contains("@JsonKey(name: 'w')"));
    });

    test('no @JsonKey when jsonName is null', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          kind: ZorphyKind.valueObject,
          fields: [FieldDefinition(name: 'width', type: 'double')],
        ),
        const [],
      );
      expect(source, isNot(contains('@JsonKey')));
    });

    test('nullable field type does not double the ?', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Box',
          kind: ZorphyKind.valueObject,
          fields: [FieldDefinition(name: 'x', type: 'int', nullable: true)],
        ),
        const [],
      );
      expect(source, contains('int? get x;'));
      expect(source, isNot(contains('int??')));
    });
  });

  group('generate — union variants', () {
    test('union with variants emits variant classes', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Result',
          isSealed: true,
          fields: [FieldDefinition(name: 'code', type: 'int')],
          variants: [
            UnionVariantDefinition(name: 'Ok'),
            UnionVariantDefinition(
              name: 'Err',
              fields: [FieldDefinition(name: 'message', type: 'String')],
            ),
          ],
        ),
        const [],
      );
      expect(source, contains(r'$Ok'));
      expect(source, contains(r'$Err'));
      expect(source, contains('final String message;'));
    });

    test('variant field overrides common field with same name', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Result',
          isSealed: true,
          fields: [FieldDefinition(name: 'value', type: 'String')],
          variants: [
            UnionVariantDefinition(
              name: 'Custom',
              fields: [FieldDefinition(name: 'value', type: 'int')],
            ),
          ],
        ),
        const [],
      );
      // The variant class should have final int value, not final String value
      expect(source, contains('final int value;'));
    });

    test('union emits factory constructors on root', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Result',
          isSealed: true,
          variants: [UnionVariantDefinition(name: 'Ok')],
        ),
        const [],
      );
      expect(source, contains('factory'));
      expect(source, contains(r'$Ok'));
    });

    test('variant with no fields and no common fields emits empty class', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Result',
          isSealed: true,
          variants: [UnionVariantDefinition(name: 'Empty')],
        ),
        const [],
      );
      expect(source, contains(r'$Empty'));
    });
  });

  group('generate — extendsInterface normalization', () {
    test(r'plain name gets $ prefix', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: 'User'),
        const [],
      );
      expect(source, contains(r'implements $User'));
    });

    test(r'already $-prefixed name is unchanged', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: r'$User'),
        const [],
      );
      expect(source, contains(r'implements $User'));
    });

    test(r'double-$$ sealed class name is unchanged', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Admin', extendsInterface: r'$$Shape'),
        const [],
      );
      expect(source, contains(r'implements $$Shape'));
    });
  });

  group('generate — static members', () {
    test('emits static final field from name:type:value entry', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          kind: ZorphyKind.valueObject,
          staticMembers: ['defaultTimeout:int:30'],
        ),
        const [],
      );
      expect(source, contains('static final int defaultTimeout = 30;'));
    });

    test('skips entry without two colons', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          kind: ZorphyKind.valueObject,
          staticMembers: ['bad_entry'],
        ),
        const [],
      );
      expect(source, isNot(contains('static final')));
    });

    test('skips entry with only one colon', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          kind: ZorphyKind.valueObject,
          staticMembers: ['name:onlyone'],
        ),
        const [],
      );
      expect(source, isNot(contains('static final')));
    });

    test('trims whitespace from name, type, and value', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          kind: ZorphyKind.valueObject,
          staticMembers: ['  key : String : hello  '],
        ),
        const [],
      );
      expect(source, contains('static final String key = hello;'));
    });

    test('value can contain colons', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(
          name: 'Config',
          kind: ZorphyKind.valueObject,
          staticMembers: ["url:String:'http://example.com'"],
        ),
        const [],
      );
      expect(
        source,
        contains("static final String url = 'http://example.com';"),
      );
    });
  });

  group('generate — imports', () {
    test('plain single-quoted import is emitted', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        ["import '../a.dart';"],
      );
      expect(source, contains("import '../a.dart';"));
    });

    test('imports are sorted', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        ["import 'z.dart';", "import 'a.dart';"],
      );
      final aIdx = source.indexOf("import 'a.dart';");
      final zIdx = source.indexOf("import 'z.dart';");
      expect(aIdx, lessThan(zIdx));
    });

    test('non-import string is preserved as code', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        ['// just a comment'],
      );
      expect(source, contains('// just a comment'));
    });

    test('double-quoted import is normalized to single quotes', () {
      final source = EntityTemplateGenerator.generate(
        const EntityConfig(name: 'Todo'),
        ['import "b.dart";'],
      );
      expect(source, contains("import 'b.dart';"));
    });
  });

  group('generateSubtype', () {
    test('emits subtype class with parent', () {
      final source = EntityTemplateGenerator.generateSubtype(
        const EntityConfig(name: 'Shape', isSealed: true),
        const EntityConfig(name: 'Circle'),
        'Shape',
        true,
        const [],
      );
      expect(source, contains(r'$Circle'));
      expect(source, contains('/// Circle entity (subtype of Shape)'));
      expect(source, contains(r'implements $Shape'));
    });

    test('non-sealed parent still emits implements', () {
      final source = EntityTemplateGenerator.generateSubtype(
        const EntityConfig(name: 'Base'),
        const EntityConfig(name: 'Derived'),
        'Base',
        false,
        const [],
      );
      expect(source, contains(r'implements $Base'));
    });
  });

  group('generateInlineSubtype', () {
    test('emits inline subtype class', () {
      final source = EntityTemplateGenerator.generateInlineSubtype(
        'Square',
        'Shape',
        true,
        const [],
        const EntityConfig(name: 'Shape', isSealed: true),
      );
      expect(source, contains(r'$Square'));
      expect(source, contains('/// Square entity (subtype of Shape)'));
      expect(source, contains(r'implements $Shape'));
    });

    test('with fields emits getters', () {
      final source = EntityTemplateGenerator.generateInlineSubtype(
        'Rect',
        'Shape',
        true,
        const [
          FieldDefinition(name: 'w', type: 'double'),
          FieldDefinition(name: 'h', type: 'double'),
        ],
        const EntityConfig(name: 'Shape', isSealed: true),
      );
      expect(source, contains('double get w;'));
      expect(source, contains('double get h;'));
    });
  });

  group('generateFieldInsertions', () {
    test('returns field body without class wrapper', () {
      final result = EntityTemplateGenerator.generateFieldInsertions(const [
        FieldDefinition(name: 'x', type: 'int'),
        FieldDefinition(name: 'y', type: 'int'),
      ]);
      expect(result, contains('int get x;'));
      expect(result, contains('int get y;'));
      expect(result, isNot(contains('_FieldInsertions')));
      expect(result, isNot(contains('abstract class')));
    });

    test('empty fields returns empty body', () {
      final result = EntityTemplateGenerator.generateFieldInsertions(const []);
      expect(result, isEmpty);
    });

    test('field with jsonName includes @JsonKey', () {
      final result = EntityTemplateGenerator.generateFieldInsertions(const [
        FieldDefinition(name: 'x', type: 'int', jsonName: 'ex'),
      ]);
      expect(result, contains("@JsonKey(name: 'ex')"));
    });
  });

  group('emitLibrary', () {
    test('with name sets library name', () {
      final result = EntityTemplateGenerator.emitLibrary([], name: 'my_lib');
      expect(result, contains('library my_lib;'));
    });

    test('without name omits library directive', () {
      final result = EntityTemplateGenerator.emitLibrary([]);
      expect(result, isNot(contains('library ')));
    });
  });
}
