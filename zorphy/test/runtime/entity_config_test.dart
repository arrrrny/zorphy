/// Row 67 (specs/440): pin every behavior in entity_config.dart.
library;

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

EntityConfig base() => EntityConfig(
  name: 'n',
  fields: const [FieldDefinition(name: 'f', type: 'T')],
  explicitSubtypes: const ['s'],
  variants: const [UnionVariantDefinition(name: 'v')],
  typeKey: 'tk',
  subtypeWireValue: 'sw',
  staticMembers: const ['a:b:c'],
);

void main() {
  group('effectiveArchetype', () {
    test('explicit archetype wins over legacy inputs', () {
      expect(
        EntityConfig(
          name: 'n',
          archetype: ZorphyArchetype.intent,
          isSealed: true,
          kind: ZorphyKind.valueObject,
        ).effectiveArchetype,
        ZorphyArchetype.intent,
      );
    });

    test('isSealed lowers to union when archetype is absent', () {
      expect(
        EntityConfig(name: 'n', isSealed: true).effectiveArchetype,
        ZorphyArchetype.union,
      );
    });

    test('kind lowers entity vs value', () {
      expect(
        EntityConfig(name: 'n').effectiveArchetype,
        ZorphyArchetype.entity,
      );
      expect(
        EntityConfig(
          name: 'n',
          kind: ZorphyKind.valueObject,
        ).effectiveArchetype,
        ZorphyArchetype.value,
      );
    });
  });

  group('name transforms', () {
    test('EntityConfig.className pascalizes separators and strips dollars', () {
      expect(
        EntityConfig(name: r'$user_profile-x y').className,
        'UserProfileXY',
      );
      expect(EntityConfig(name: r'$A').className, 'A');
      expect(EntityConfig(name: '').className, '');
      expect(EntityConfig(name: '_x__y_').className, 'XY');
      expect(EntityConfig(name: r'a$b').className, 'Ab');
      expect(EntityConfig(name: r'a_$_b').className, 'AB');
    });

    test('EntityConfig.snakeName underscores after index 0 only', () {
      expect(EntityConfig(name: 'UserProfile').snakeName, 'user_profile');
      expect(EntityConfig(name: 'ABC').snakeName, 'a_b_c');
      expect(EntityConfig(name: 'a').snakeName, 'a');
      expect(EntityConfig(name: '1abc_x').snakeName, '1abc_x');
      expect(EntityConfig(name: '').snakeName, '');
    });

    test('EnumConfig mirrors the same transforms', () {
      expect(EnumConfig(name: r'$color_mode-x').className, 'ColorModeX');
      expect(EnumConfig(name: 'ColorMode').snakeName, 'color_mode');
      expect(EnumConfig(name: '').className, '');
      expect(EnumConfig(name: 'x').defaultOutputDir, 'lib/src/domain/entities');
    });

    test('UnionVariantDefinition pascalizes and lower-camel-cases', () {
      const v = UnionVariantDefinition(name: r'$$my_variant-x');
      expect(v.className, 'MyVariantX');
      expect(v.factoryName, 'myVariantX');
      expect(const UnionVariantDefinition(name: '').className, '');
      expect(const UnionVariantDefinition(name: '').factoryName, '');
      expect(const UnionVariantDefinition(name: 'x').className, 'X');
      expect(const UnionVariantDefinition(name: 'x').factoryName, 'x');
    });
  });

  group('FieldDefinition.parse', () {
    test('two-part with trim and defaults', () {
      final f = FieldDefinition.parse(' id : String ');
      expect(f.name, 'id');
      expect(f.type, 'String');
      expect(f.nullable, isFalse);
      expect(f.isExternal, isFalse);
      expect(f.jsonName, isNull);
      expect(f.fullType, 'String');
    });

    test('nullable marker strips and flips fullType', () {
      final f = FieldDefinition.parse('note:String?');
      expect(f.type, 'String');
      expect(f.nullable, isTrue);
      expect(f.fullType, 'String?');
      // Pre-`?`ed explicit construction keeps fullType honest.
      const raw = FieldDefinition(name: 'x', type: 'List<int>?');
      expect(raw.fullType, 'List<int>?');
      const already = FieldDefinition(name: 'x', type: 'Int?', nullable: true);
      expect(already.fullType, 'Int?');
      const notNullable = FieldDefinition(name: 'x', type: 'Int?');
      expect(notNullable.fullType, 'Int?');
    });

    test('bang prefix marks external', () {
      final f = FieldDefinition.parse('url:!WebUri?');
      expect(f.isExternal, isTrue);
      expect(f.type, 'WebUri');
      expect(f.nullable, isTrue);
      expect(f.fullType, 'WebUri?');
    });

    test('json meta extracts wire name', () {
      final f = FieldDefinition.parse(r'in_:String:json=in ');
      expect(f.jsonName, 'in');
      final emptyish = FieldDefinition.parse('a:b:json=  x  ');
      expect(emptyish.jsonName, 'x');
    });

    test('length and format errors', () {
      expect(() => FieldDefinition.parse('lonely'), throwsArgumentError);
      expect(() => FieldDefinition.parse('a:b:c:d'), throwsArgumentError);
      expect(() => FieldDefinition.parse('a:b:wrong=x'), throwsArgumentError);
      expect(() => FieldDefinition.parse('a:b:json='), throwsArgumentError);
      expect(() => FieldDefinition.parse(r'a:!'), throwsArgumentError);
    });

    test('copyWith overlays and defaults', () {
      const f = FieldDefinition(
        name: 'n',
        type: 't',
        nullable: true,
        jsonName: 'j',
        isExternal: true,
      );
      final same = f.copyWith();
      expect(same.name, 'n');
      expect(same.type, 't');
      expect(same.nullable, isTrue);
      expect(same.jsonName, 'j');
      expect(same.isExternal, isTrue);
      final over = f.copyWith(
        name: 'N',
        type: 'T',
        nullable: false,
        jsonName: 'J',
        isExternal: false,
      );
      expect(over.name, 'N');
      expect(over.type, 'T');
      expect(over.nullable, isFalse);
      expect(over.jsonName, 'J');
      expect(over.isExternal, isFalse);
    });
  });

  group('EntityConfig defaults and copyWith', () {
    test('documented defaults', () {
      final c = EntityConfig(name: 'x');
      expect(c.generateJson, isTrue);
      expect(c.generateCopyWithFn, isFalse);
      expect(c.generateCompareTo, isTrue);
      expect(c.isSealed, isFalse);
      expect(c.isNonSealed, isFalse);
      expect(c.generateFilter, isFalse);
      expect(c.generateSubtypes, isFalse);
      expect(c.dryRun, isFalse);
      expect(c.prefixNested, isTrue);
      expect(c.kind, ZorphyKind.entity);
      expect(c.principalKey, 'id');
      expect(c.outputDir, isNull);
      expect(c.packageName, isNull);
      expect(c.extendsInterface, isNull);
      expect(c.replaySafe, isNull);
      expect(c.archetype, isNull);
      expect(c.defaultOutputDir, 'lib/src/domain/entities');
    });

    test('copyWith round-trips every populated field', () {
      final c = base();
      final same = c.copyWith();
      for (final pair in [
        (same.name, c.name),
        (same.outputDir, c.outputDir),
        (same.packageName, c.packageName),
        (same.extendsInterface, c.extendsInterface),
        (same.typeKey, c.typeKey),
        (same.subtypeWireValue, c.subtypeWireValue),
        (same.principalKey, c.principalKey),
      ]) {
        expect(pair.$1, pair.$2);
      }
      expect(same.fields.map((f) => f.name), c.fields.map((f) => f.name));
      expect(same.explicitSubtypes, c.explicitSubtypes);
      expect(same.variants.map((v) => v.name), c.variants.map((v) => v.name));
      expect(same.staticMembers, c.staticMembers);
      expect(same.kind, c.kind);
      expect(same.archetype, c.archetype);
      expect(same.replaySafe, c.replaySafe);
    });

    test('copyWith flips booleans and replaces lists', () {
      final c = base().copyWith(
        name: 'other',
        generateJson: false,
        generateCopyWithFn: true,
        generateCompareTo: false,
        isSealed: true,
        isNonSealed: true,
        generateFilter: true,
        generateSubtypes: true,
        dryRun: true,
        prefixNested: false,
        kind: ZorphyKind.valueObject,
        archetype: ZorphyArchetype.union,
        principalKey: 'pk',
        replaySafe: true,
        fields: const [FieldDefinition(name: 'g', type: 'G')],
        explicitSubtypes: const ['t1', 't2'],
        variants: const [UnionVariantDefinition(name: 'w')],
        staticMembers: const ['d:e:f'],
      );
      expect(c.name, 'other');
      expect(c.generateJson, isFalse);
      expect(c.generateCopyWithFn, isTrue);
      expect(c.generateCompareTo, isFalse);
      expect(c.isSealed, isTrue);
      expect(c.isNonSealed, isTrue);
      expect(c.generateFilter, isTrue);
      expect(c.generateSubtypes, isTrue);
      expect(c.dryRun, isTrue);
      expect(c.prefixNested, isFalse);
      expect(c.kind, ZorphyKind.valueObject);
      expect(c.archetype, ZorphyArchetype.union);
      expect(c.principalKey, 'pk');
      expect(c.replaySafe, isTrue);
      expect(c.fields.single.name, 'g');
      expect(c.explicitSubtypes, ['t1', 't2']);
      expect(c.variants.single.name, 'w');
      expect(c.staticMembers, ['d:e:f']);
    });

    test('copyWith replaySafe false is preserved (nullable overlay)', () {
      final c = EntityConfig(
        name: 'n',
        replaySafe: true,
      ).copyWith(replaySafe: false);
      expect(c.replaySafe, isFalse);
    });
  });

  group('results', () {
    test('EntityResult success and failure shapes', () {
      const ok = EntityResult(className: 'A', filePath: 'a', content: 'c');
      expect(ok.isSuccess, isTrue);
      expect(ok.created, isTrue);
      expect(ok.imports, isEmpty);
      expect(ok.fields, isEmpty);
      expect(ok.error, isNull);
      expect(ok.stackTrace, isNull);
      const fail = EntityResult.failure('boom', stackTrace: 'st');
      expect(fail.isSuccess, isFalse);
      expect(fail.created, isFalse);
      expect(fail.className, '');
      expect(fail.filePath, '');
      expect(fail.content, '');
      expect(fail.error, 'boom');
      expect(fail.stackTrace, 'st');
      const errored = EntityResult(
        className: 'A',
        filePath: 'a',
        content: 'c',
        error: 'e',
      );
      expect(errored.isSuccess, isFalse);
      const notCreated = EntityResult(
        className: 'A',
        filePath: 'a',
        content: 'c',
        created: false,
      );
      expect(notCreated.isSuccess, isFalse);
    });

    test('EnumResult success and failure shapes', () {
      const ok = EnumResult(enumName: 'E', filePath: 'e', content: 'c');
      expect(ok.isSuccess, isTrue);
      expect(ok.created, isTrue);
      const fail = EnumResult.failure('nope', stackTrace: 'st');
      expect(fail.isSuccess, isFalse);
      expect(fail.enumName, '');
      expect(fail.error, 'nope');
      expect(fail.stackTrace, 'st');
      const errored = EnumResult(
        enumName: 'E',
        filePath: 'e',
        content: 'c',
        error: 'x',
      );
      expect(errored.isSuccess, isFalse);
      const notCreated = EnumResult(
        enumName: 'E',
        filePath: 'e',
        content: 'c',
        created: false,
      );
      expect(notCreated.isSuccess, isFalse);
    });
  });
}
