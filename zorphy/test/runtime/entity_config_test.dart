import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

void main() {
  // `IndexDefinition.parse` reads the `--index` value: `field[,field...]`
  // optionally suffixed `:unique`. Every branch of the marker test on
  // `text.lastIndexOf(':')` is observable only through an input that starts,
  // ends or omits the marker, so each case below pins ONE arm (mutation
  // survivors, batch 2; AGENTS.md rule 8).
  group('IndexDefinition.parse --index', () {
    test('a bare component list sets no uniqueness flag', () {
      final index = IndexDefinition.parse('sellerId,sku');
      expect(index.fields, ['sellerId', 'sku']);
      expect(index.unique, isFalse);
    });

    test('a trailing `:unique` suffix is a flag, not a component', () {
      final index = IndexDefinition.parse('sellerId,sku:unique');
      expect(index.fields, ['sellerId', 'sku']);
      expect(index.unique, isTrue);
    });

    test('the suffix is matched on its trimmed text only', () {
      // `: unique ` is still the flag: the marker arm compares the trimmed
      // tail, so a `!=` mutant both accepts `:desc` and rejects the untrimmed
      // spelling.
      final index = IndexDefinition.parse('sellerId: unique ');
      expect(index.fields, ['sellerId']);
      expect(index.unique, isTrue);
    });

    test('a non-`unique` suffix stays a literal component', () {
      // The marker is only consumed when the tail IS `unique`; a `!=` mutant
      // strips any colon suffix and drops the component.
      final index = IndexDefinition.parse('sellerId:desc');
      expect(index.fields, ['sellerId:desc']);
      expect(index.unique, isFalse);
    });

    test('the word `unique` with no colon is an ordinary component', () {
      // `lastIndexOf(':')` is -1 here: the marker arm must not fire, and it
      // must not slice with a negative index (`||` and a whole-condition
      // negation both do).
      final index = IndexDefinition.parse('unique');
      expect(index.fields, ['unique']);
      expect(index.unique, isFalse);
    });

    test('a marker at index 0 consumes the empty component list', () {
      // `:unique` puts the marker at index 0. The arm is `>= 0`, so the flag is
      // consumed and nothing is left — an empty list, which is rejected. A
      // `marker > 0` mutant skips the arm and ships `:unique` as a field name.
      expect(() => IndexDefinition.parse(':unique'), throwsArgumentError);
    });

    test('components are trimmed and blanks are dropped', () {
      final index = IndexDefinition.parse(' sellerId , sku , ');
      expect(index.fields, ['sellerId', 'sku']);
      expect(index.unique, isFalse);
    });

    test('an empty list is rejected', () {
      // A double-negated `!seen.add` mutant rejects the FIRST component, so
      // this case is not the one that pins it; it pins the emptiness guard.
      expect(() => IndexDefinition.parse(' , '), throwsArgumentError);
    });

    test('a repeated component is rejected', () {
      expect(
        () => IndexDefinition.parse('sellerId,sku,sellerId'),
        throwsArgumentError,
      );
    });

    test('a list of distinct components is accepted by the dedupe guard', () {
      // The dedupe arm is `if (!seen.add(field))`: negated twice it throws on
      // the first component, so a non-duplicate list must survive both.
      final index = IndexDefinition.parse('a,b,c:unique');
      expect(index.fields, ['a', 'b', 'c']);
      expect(index.unique, isTrue);
    });
  });

  group('UnionVariantDefinition.className', () {
    test('pascal-cases a snake name', () {
      const v = UnionVariantDefinition(name: 'admin_user');
      expect(v.className, 'AdminUser');
    });

    test('strips leading dollars', () {
      const v = UnionVariantDefinition(name: r'$$Admin');
      expect(v.className, 'Admin');
    });

    test('handles empty parts from repeated separators', () {
      const v = UnionVariantDefinition(name: 'a__b');
      expect(v.className, 'AB');
    });

    test('splits on hyphens', () {
      const v = UnionVariantDefinition(name: 'admin-user');
      expect(v.className, 'AdminUser');
    });
  });

  group('EntityConfig principalKeyFields (issue #843)', () {
    test('the default is the scalar `id` identity', () {
      const c = EntityConfig(name: 'Product');
      expect(c.principalKeyFields, ['id']);
    });

    test('a comma-separated list is the ORDERED composite identity', () {
      const c = EntityConfig(name: 'CatalogItem', principalKey: 'sellerId,sku');
      // Declaration order IS identity order: a swap is a different identity.
      expect(c.principalKeyFields, ['sellerId', 'sku']);
    });

    test('blank components are dropped, so a trailing comma is not a key', () {
      const c = EntityConfig(name: 'X', principalKey: ' a , , b ,');
      expect(c.principalKeyFields, ['a', 'b']);
    });

    test('a repeated component is rejected, not folded into the list', () {
      const c = EntityConfig(name: 'X', principalKey: 'id,id');
      expect(() => c.principalKeyFields, throwsArgumentError);
    });

    test('an all-blank value has no components at all', () {
      const c = EntityConfig(name: 'X', principalKey: ' , ');
      expect(c.principalKeyFields, isEmpty);
    });
  });

  group('EntityConfig effectiveArchetype', () {
    test('explicit archetype wins', () {
      const c = EntityConfig(
        name: 'X',
        archetype: ZorphyArchetype.state,
        isSealed: true,
      );
      expect(c.effectiveArchetype, ZorphyArchetype.state);
    });

    test('sealed implies union', () {
      const c = EntityConfig(name: 'X', isSealed: true);
      expect(c.effectiveArchetype, ZorphyArchetype.union);
    });

    test('entity kind yields entity', () {
      const c = EntityConfig(name: 'X', kind: ZorphyKind.entity);
      expect(c.effectiveArchetype, ZorphyArchetype.entity);
    });

    test('non-entity kind yields value', () {
      const c = EntityConfig(name: 'X', kind: ZorphyKind.valueObject);
      expect(c.effectiveArchetype, ZorphyArchetype.value);
    });
  });

  group('EntityConfig className / snakeName', () {
    test('className pascal-cases and strips dollars', () {
      const c = EntityConfig(name: r'$user_profile');
      expect(c.className, 'UserProfile');
    });

    test('className splits on hyphens', () {
      const c = EntityConfig(name: 'user-profile');
      expect(c.className, 'UserProfile');
    });

    test('snakeName reverses className', () {
      const c = EntityConfig(name: 'UserProfile');
      expect(c.snakeName, 'user_profile');
    });

    test('defaultOutputDir is the entities path', () {
      const c = EntityConfig(name: 'X');
      expect(c.defaultOutputDir, 'lib/src/domain/entities');
    });
  });

  group('EnumConfig className / snakeName', () {
    test('className pascal-cases', () {
      const e = EnumConfig(name: 'user_role');
      expect(e.className, 'UserRole');
    });

    test('className splits on hyphens', () {
      const e = EnumConfig(name: 'user-role');
      expect(e.className, 'UserRole');
    });

    test('snakeName reverses className', () {
      const e = EnumConfig(name: 'UserRole');
      expect(e.snakeName, 'user_role');
    });

    test('defaultOutputDir is the entities path', () {
      const e = EnumConfig(name: 'X');
      expect(e.defaultOutputDir, 'lib/src/domain/entities');
    });
  });

  group('EntityResult.isSuccess', () {
    test('success requires no error and created', () {
      const ok = EntityResult(className: 'X', filePath: '/x', content: '');
      expect(ok.isSuccess, isTrue);
    });

    test('error makes it a failure', () {
      const err = EntityResult(
        className: 'X',
        filePath: '/x',
        content: '',
        error: 'boom',
      );
      expect(err.isSuccess, isFalse);
    });

    test('not-created makes it a failure', () {
      const nc = EntityResult(
        className: 'X',
        filePath: '/x',
        content: '',
        created: false,
      );
      expect(nc.isSuccess, isFalse);
    });
  });

  group('EnumResult.isSuccess', () {
    test('success requires no error and created', () {
      const ok = EnumResult(enumName: 'X', filePath: '/x', content: '');
      expect(ok.isSuccess, isTrue);
    });

    test('error makes it a failure', () {
      const err = EnumResult(
        enumName: 'X',
        filePath: '/x',
        content: '',
        error: 'boom',
      );
      expect(err.isSuccess, isFalse);
    });

    test('not-created makes it a failure', () {
      const nc = EnumResult(
        enumName: 'X',
        filePath: '/x',
        content: '',
        created: false,
      );
      expect(nc.isSuccess, isFalse);
    });
  });

  group('FieldDefinition.parse external edge cases', () {
    test('bare ! throws', () {
      expect(() => FieldDefinition.parse('url:!'), throwsArgumentError);
    });
  });

  group('UnionVariantDefinition.factoryName', () {
    test('lower-camel-cases the class name', () {
      const v = UnionVariantDefinition(name: 'admin_user');
      expect(v.factoryName, 'adminUser');
    });

    test('an empty class name yields an empty factory name', () {
      const v = UnionVariantDefinition(name: r'$$');
      expect(v.className, isEmpty);
      expect(v.factoryName, isEmpty);
    });
  });

  group('FieldDefinition.fullType', () {
    test('a nullable field gains a trailing question mark', () {
      const f = FieldDefinition(name: 'note', type: 'String', nullable: true);
      expect(f.fullType, 'String?');
    });

    test('a non-nullable field is returned unchanged', () {
      const f = FieldDefinition(name: 'id', type: 'String');
      expect(f.fullType, 'String');
    });

    test('a type that already ends in ? is not doubled', () {
      const f = FieldDefinition(name: 'note', type: 'String?', nullable: true);
      expect(f.fullType, 'String?');
    });
  });

  group('FieldDefinition.parse forms', () {
    test('name:type yields a plain required field', () {
      final f = FieldDefinition.parse('id:String');
      expect(f.name, 'id');
      expect(f.type, 'String');
      expect(f.nullable, isFalse);
      expect(f.jsonName, isNull);
      expect(f.isExternal, isFalse);
    });

    test('a trailing ? marks the field nullable and is stripped', () {
      final f = FieldDefinition.parse('note:String?');
      expect(f.type, 'String');
      expect(f.nullable, isTrue);
    });

    test('the ! prefix marks an external type and is stripped', () {
      final f = FieldDefinition.parse('url:!WebUri?');
      expect(f.type, 'WebUri');
      expect(f.isExternal, isTrue);
      expect(f.nullable, isTrue);
    });

    test('json= sets the wire name', () {
      final f = FieldDefinition.parse('in_:String:json=in');
      expect(f.name, 'in_');
      expect(f.jsonName, 'in');
    });

    test('a single part throws', () {
      expect(() => FieldDefinition.parse('id'), throwsArgumentError);
    });

    test('an unknown extra meta token throws', () {
      expect(
        () => FieldDefinition.parse('a:String:json=x;extra'),
        throwsArgumentError,
      );
    });

    test('meta without the json= prefix throws', () {
      expect(
        () => FieldDefinition.parse('a:String:wire=x'),
        throwsArgumentError,
      );
    });

    test('an empty json= wire name throws', () {
      expect(
        () => FieldDefinition.parse('a:String:json='),
        throwsArgumentError,
      );
    });
  });

  group('copyWith preserves and overrides', () {
    test('EntityConfig.copyWith overrides a field and keeps the rest', () {
      const c = EntityConfig(name: 'X', packageName: 'pkg');
      final n = c.copyWith(name: 'Y');
      expect(n.name, 'Y');
      expect(n.packageName, 'pkg');
    });

    test('EntityConfig.copyWith overrides every field', () {
      const c = EntityConfig(name: 'X');
      final n = c.copyWith(
        name: 'Y',
        outputDir: '/o',
        packageName: 'p',
        fields: const [FieldDefinition(name: 'id', type: 'String')],
        generateJson: false,
        generateCopyWithFn: true,
        generateCompareTo: false,
        isSealed: true,
        isNonSealed: true,
        generateFilter: true,
        extendsInterface: 'I',
        explicitSubtypes: const ['A'],
        generateSubtypes: true,
        dryRun: true,
        prefixNested: false,
        kind: ZorphyKind.valueObject,
        archetype: ZorphyArchetype.intent,
        principalKey: 'pk',
        replaySafe: true,
        variants: const [UnionVariantDefinition(name: 'a_b')],
        typeKey: 'k',
        subtypeWireValue: 'w',
        staticMembers: const ['a:String:b'],
      );
      expect(n.name, 'Y');
      expect(n.outputDir, '/o');
      expect(n.packageName, 'p');
      expect(n.fields.single.name, 'id');
      expect(n.generateJson, isFalse);
      expect(n.generateCopyWithFn, isTrue);
      expect(n.generateCompareTo, isFalse);
      expect(n.isSealed, isTrue);
      expect(n.isNonSealed, isTrue);
      expect(n.generateFilter, isTrue);
      expect(n.extendsInterface, 'I');
      expect(n.explicitSubtypes, ['A']);
      expect(n.generateSubtypes, isTrue);
      expect(n.dryRun, isTrue);
      expect(n.prefixNested, isFalse);
      expect(n.kind, ZorphyKind.valueObject);
      expect(n.archetype, ZorphyArchetype.intent);
      expect(n.principalKey, 'pk');
      expect(n.replaySafe, isTrue);
      expect(n.variants.single.name, 'a_b');
      expect(n.typeKey, 'k');
      expect(n.subtypeWireValue, 'w');
      expect(n.staticMembers, ['a:String:b']);
    });

    test('FieldDefinition.copyWith overrides and preserves', () {
      const f = FieldDefinition(name: 'a', type: 'A');
      final n = f.copyWith(name: 'b', nullable: true, jsonName: 'j');
      expect(n.name, 'b');
      expect(n.type, 'A');
      expect(n.nullable, isTrue);
      expect(n.jsonName, 'j');
      expect(n.isExternal, isFalse);

      final e = f.copyWith(type: 'B', isExternal: true);
      expect(e.type, 'B');
      expect(e.isExternal, isTrue);
      expect(e.name, 'a');
    });
  });

  group('failure constructors', () {
    test('EntityResult.failure clears the payload and is not a success', () {
      const r = EntityResult.failure('boom', stackTrace: 'trace');
      expect(r.error, 'boom');
      expect(r.stackTrace, 'trace');
      expect(r.className, isEmpty);
      expect(r.filePath, isEmpty);
      expect(r.content, isEmpty);
      expect(r.imports, isEmpty);
      expect(r.fields, isEmpty);
      expect(r.created, isFalse);
      expect(r.isSuccess, isFalse);
    });

    test('EnumResult.failure clears the payload and is not a success', () {
      const r = EnumResult.failure('boom', stackTrace: 'trace');
      expect(r.error, 'boom');
      expect(r.stackTrace, 'trace');
      expect(r.enumName, isEmpty);
      expect(r.filePath, isEmpty);
      expect(r.content, isEmpty);
      expect(r.created, isFalse);
      expect(r.isSuccess, isFalse);
    });
  });

  group('IndexDefinition.parse (issue #996)', () {
    test('a trailing :unique marker is stripped and flagged', () {
      final index = IndexDefinition.parse('sellerId,sku:unique');
      expect(index.fields, ['sellerId', 'sku']);
      expect(index.unique, isTrue);
    });

    test('a colon that does not end in unique stays in the component', () {
      final index = IndexDefinition.parse('a:uniq');
      expect(index.fields, ['a:uniq']);
      expect(index.unique, isFalse);
    });

    test('a leading :unique leaves no components and is rejected', () {
      // The marker is only a marker when it is not the whole text: stripping
      // `:unique` at offset 0 leaves nothing to index, which is an error.
      expect(() => IndexDefinition.parse(':unique'), throwsArgumentError);
    });

    test('a repeated component is rejected', () {
      expect(() => IndexDefinition.parse('a,a'), throwsArgumentError);
    });

    test('distinct components are accepted', () {
      expect(IndexDefinition.parse('a,b').fields, ['a', 'b']);
    });
  });
}
