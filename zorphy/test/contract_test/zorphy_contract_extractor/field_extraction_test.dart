// Mirrored asserting test for
// `lib/src/contract_test/zorphy_contract_extractor/field_extraction.dart`
// (AGENTS.md §3.9): the field-extraction logic (`_fields`, `_fieldSpec`,
// `_typeOverrideFor`, `_pointerPaths`) moved there in the #1347 split. Each
// test drives `ZorphyContractExtractor.extractFromLibrary`, the public entry,
// so the moved logic is pinned exactly as it was inline in the facade.
@Timeout(Duration(minutes: 3))
library;

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/contract_test_ast_emitter.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_extractor.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The real `package:zorphy_annotation` surface, stubbed in memory so
/// `build_test` resolves the annotation constants without a pub resolution.
const String _annotationStub = r'''
library zorphy_annotation;

final class ZorphyValue {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyEntity {
  final Symbol? principalKey;
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyEntity({
    this.principalKey,
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyUnion {
  final String discriminator;
  final List<Type> explicitSubTypes;
  final List<Type> subTypes;
  const ZorphyUnion({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
    this.subTypes = const <Type>[],
  });
}

final class JsonKey {
  final String? name;
  const JsonKey({this.name});
}

final class ZorphyField<T extends Object?, V extends Object?> {
  final String name;
  final String jsonKey;
  final String? wireName;
  final bool ignore;
  final bool? includeIfNull;
  final bool includeInDigest;
  const ZorphyField({
    this.name = '',
    this.jsonKey = '',
    this.wireName,
    this.ignore = false,
    this.includeIfNull,
    this.includeInDigest = true,
  });
}
''';

Future<List<ZorphyContractSpec>> extract(
  String source, {
  ZorphyContractExtractor extractor = const ZorphyContractExtractor(),
}) async {
  final specs = <ZorphyContractSpec>[];
  await resolveSources<void>(
    <String, String>{
      'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
      'sample_pkg|lib/src/sample.dart': source,
    },
    (Resolver resolver) async {
      final library = await resolver.libraryFor(
        AssetId('sample_pkg', 'lib/src/sample.dart'),
        allowSyntaxErrors: true,
      );
      specs.addAll(extractor.extractFromLibrary(library));
    },
  );
  return specs;
}

ZorphyContractFieldSpec _field(
  List<ZorphyContractSpec> specs,
  String archetype,
  String name,
) => specs
    .singleWhere((s) => s.archetypeName == archetype)
    .variants
    .single
    .fields
    .firstWhere((f) => f.name == name);

void main() {
  test(
    'field: DartCore scalars and time kinds map to their wire kinds',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaScalars {
  String get text;
  int get count;
  double? ratio;
  num? numField;
  bool? flag;
  DateTime? when;
  Duration? lapse;
  Uri? locator;
  BigInt? big;
}
''');
      final fields = specs.single.variants.single.fields;
      expect(
        fields.firstWhere((f) => f.name == 'text').typeKind,
        ContractFieldTypeKind.string,
      );
      expect(
        fields.firstWhere((f) => f.name == 'count').typeKind,
        ContractFieldTypeKind.int,
      );
      expect(
        fields.firstWhere((f) => f.name == 'ratio').typeKind,
        ContractFieldTypeKind.double,
      );
      expect(
        fields.firstWhere((f) => f.name == 'numField').typeKind,
        ContractFieldTypeKind.num,
      );
      expect(
        fields.firstWhere((f) => f.name == 'flag').typeKind,
        ContractFieldTypeKind.bool,
      );
      expect(
        fields.firstWhere((f) => f.name == 'when').typeKind,
        ContractFieldTypeKind.dateTime,
      );
      expect(
        fields.firstWhere((f) => f.name == 'lapse').typeKind,
        ContractFieldTypeKind.duration,
      );
      expect(
        fields.firstWhere((f) => f.name == 'locator').typeKind,
        ContractFieldTypeKind.uri,
      );
      expect(
        fields.firstWhere((f) => f.name == 'big').typeKind,
        ContractFieldTypeKind.bigInt,
      );
      // nullable scalars keep their nullability.
      expect(fields.firstWhere((f) => f.name == 'ratio').isNullable, isTrue);
    },
  );

  test(
    'field: List/Set/Map containers build element/key/value sub-fields',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaContainers {
  List<int> ids;
  Set<String> tags;
  Map<String, int> lookup;
}
''');
      final ids = _field(specs, 'ZfaContainers', 'ids');
      expect(ids.typeKind, ContractFieldTypeKind.list);
      expect(ids.dartTypeSource, 'List<int>');
      expect(ids.elementType!.typeKind, ContractFieldTypeKind.int);
      expect(ids.elementType!.name, 'idsItem');

      final tags = _field(specs, 'ZfaContainers', 'tags');
      expect(tags.typeKind, ContractFieldTypeKind.set);
      expect(tags.elementType!.name, 'tagsItem');

      final lookup = _field(specs, 'ZfaContainers', 'lookup');
      expect(lookup.typeKind, ContractFieldTypeKind.map);
      expect(lookup.keyType!.name, 'lookupKey');
      expect(lookup.elementType!.name, 'lookupValue');
    },
  );

  test('field: enums carry their constants and an enum-valued container keeps them', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum ZfaLevel { low, medium, high }

@ZorphyValue()
abstract class \$ZfaEnums {
  ZfaLevel level;
  List<ZfaLevel> path;
}
''');
    final level = _field(specs, 'ZfaEnums', 'level');
    expect(level.typeKind, ContractFieldTypeKind.enumType);
    expect(level.enumValues, ['low', 'medium', 'high']);
    final path = _field(specs, 'ZfaEnums', 'path');
    expect(path.typeKind, ContractFieldTypeKind.list);
    expect(path.elementType!.typeKind, ContractFieldTypeKind.enumType);
    expect(path.elementType!.enumValues, ['low', 'medium', 'high']);
  });

  test('field: a nested archetype samples a nested variant and a cycle does not expand', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaNode {
  String get id;
  \$ZfaNode? child;
}

@ZorphyValue()
abstract class \$ZfaTree {
  \$ZfaNode root;
}
''');
    final node = _field(specs, 'ZfaTree', 'root');
    expect(node.typeKind, ContractFieldTypeKind.nestedZorphy);
    expect(node.nestedVariant, isNotNull);
    // The self-referencing `child` keeps its shape but not its expansion.
    final child = node.nestedVariant!.fields.firstWhere(
      (f) => f.name == 'child',
    );
    expect(child.typeKind, ContractFieldTypeKind.nestedZorphy);
    expect(
      child.nestedVariant,
      isNull,
      reason: 'a cycle keeps shape, not expansion',
    );
  });

  test('field: a container element inherits the owner.field override (Item/Key/Value)', () async {
    const overriding = ZorphyContractExtractor(
      typeOverrides: {'ZfaContainers.ids': 'String'},
    );
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaContainers {
  List<int> ids;
}
''', extractor: overriding);
    final ids = _field(specs, 'ZfaContainers', 'ids');
    // The container keeps its name; the element inherits the override.
    expect(ids.dartTypeSource, 'List<String>');
    expect(ids.elementType!.dartTypeSource, 'String');
  });

  test(
    'field: JsonKey renames the wire key and only a non-empty name wins',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaJson {
  @JsonKey(name: 'renamed')
  String get original;
  @JsonKey(name: '')
  String get emptyRename;
}
''');
      expect(_field(specs, 'ZfaJson', 'original').wireKey, 'renamed');
      // An empty JsonKey name falls back to the field name.
      expect(_field(specs, 'ZfaJson', 'emptyRename').wireKey, 'emptyRename');
    },
  );

  test('field: pointer paths cover every nested key exactly once', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaLeaf {
  String get leafId;
}

@ZorphyValue()
abstract class \$ZfaPointed {
  String get id;
  \$ZfaLeaf child;
}
''');
    final pointers = specs
        .singleWhere((s) => s.archetypeName == 'ZfaPointed')
        .variants
        .single
        .pointerPaths;
    expect(pointers, contains('/id'));
    expect(pointers, contains('/child'));
    // A nested pointer is prefixed by the parent path (non-cyclic here).
    expect(pointers, contains('/child/leafId'));
    expect(
      pointers.toSet().length,
      pointers.length,
      reason: 'no duplicate pointers',
    );
  });

  test('field: a nullable nested field is a descent head — nested pointers present (#1755)', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaLeaf {
  String get leafId;
}

@ZorphyValue()
abstract class \$ZfaPointed {
  String get id;
  \$ZfaLeaf? child;
}
''');
    final pointers = specs
        .singleWhere((s) => s.archetypeName == 'ZfaPointed')
        .variants
        .single
        .pointerPaths;
    expect(pointers, contains('/id'));
    expect(pointers, contains('/child'));
    // The nullable nested object is a descent head: the resolvePath emitter
    // emits /child/leafId arms (the #1755 fix) and the generated contract
    // test asserts them instead of dropping them (5.0.0 used to mask the bug
    // by dropping the nested assertions).
    expect(pointers, contains('/child/leafId'));
    expect(
      pointers.toSet().length,
      pointers.length,
      reason: 'no duplicate pointers',
    );
  });

  test('field: the generated contract test asserts the nullable nested pointer (#1755)', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaLeaf {
  String get leafId;
}

@ZorphyValue()
abstract class \$ZfaPointed {
  String get id;
  \$ZfaLeaf? child;
}
''');
    final spec = specs.singleWhere((s) => s.archetypeName == 'ZfaPointed');
    final emitted = ContractTestAstEmitter().emit(spec);
    // The generated contract test carries the nested pointer row — the #1755
    // bug silently dropped these assertions (5.0.0 masked the bug by going
    // green on an incorrect part).
    expect(emitted, contains("resolvePath('/child/leafId')"));
  });

  test('field: an unresolvable foreign type degrades to object and stays compilable', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaForeign {
  NotDefinedHere value;
  List<NotDefinedHere> items;
}
''');
    final value = _field(specs, 'ZfaForeign', 'value');
    expect(value.typeKind, ContractFieldTypeKind.object);
    final items = _field(specs, 'ZfaForeign', 'items');
    expect(items.typeKind, ContractFieldTypeKind.list);
    expect(items.elementType!.typeKind, ContractFieldTypeKind.object);
  });

  test('field: carries includeInDigest and ignore from the @ZorphyField annotation', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaDigestFlags {
  String get id;
  @ZorphyField(includeInDigest: false)
  String get refreshToken;
  @ZorphyField(ignore: true)
  String get cacheKey;
  @ZorphyField(ignore: true, includeInDigest: false)
  String get both;
}
''');
    // Defaults: an unannotated field digests and is on the wire.
    expect(_field(specs, 'ZfaDigestFlags', 'id').includeInDigest, isTrue);
    expect(_field(specs, 'ZfaDigestFlags', 'id').isIgnored, isFalse);
    // `includeInDigest: false` excludes it from the digest only.
    expect(
      _field(specs, 'ZfaDigestFlags', 'refreshToken').includeInDigest,
      isFalse,
    );
    expect(_field(specs, 'ZfaDigestFlags', 'refreshToken').isIgnored, isFalse);
    // `ignore: true` removes it from the wire; it stays digest-default.
    expect(_field(specs, 'ZfaDigestFlags', 'cacheKey').isIgnored, isTrue);
    expect(_field(specs, 'ZfaDigestFlags', 'cacheKey').includeInDigest, isTrue);
    // The two flags are independent on one field.
    expect(_field(specs, 'ZfaDigestFlags', 'both').isIgnored, isTrue);
    expect(_field(specs, 'ZfaDigestFlags', 'both').includeInDigest, isFalse);
  });

  test('field: forwards includeInDigest and ignore on enum, collections, and nested fields (G5)', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum Color { red, blue }

@ZorphyValue()
abstract class \$Meta {
  String get tag;
}

@ZorphyValue()
abstract class \$NonScalarFlags {
  @ZorphyField(includeInDigest: false, ignore: true)
  Color get color;

  @ZorphyField(includeInDigest: false, ignore: true)
  List<String> get tags;

  @ZorphyField(includeInDigest: false, ignore: true)
  Set<int> get codes;

  @ZorphyField(includeInDigest: false, ignore: true)
  Map<String, int> get counts;

  @ZorphyField(includeInDigest: false, ignore: true)
  \$Meta get meta;
}
''');
    for (final fieldName in const [
      'color',
      'tags',
      'codes',
      'counts',
      'meta',
    ]) {
      final f = _field(specs, 'NonScalarFlags', fieldName);
      expect(f.includeInDigest, isFalse, reason: '$fieldName includeInDigest');
      expect(f.isIgnored, isTrue, reason: '$fieldName isIgnored');
    }
  });

  test('field: static and private getters are skipped', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaVisibility {
  String get id;
  static final String serverVersion = '1';
  String get _secret => 'x';
}
''');
    final names = specs.single.variants.single.fields.map((f) => f.name);
    expect(names, contains('id'));
    expect(names, isNot(contains('serverVersion')));
    expect(names, isNot(contains('_secret')));
  });

  test(
    'field: a non-Set single-argument generic is not read as a Set',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class ZfaBox<T> {}

@ZorphyValue()
abstract class \$ZfaGenerics {
  ZfaBox<int> boxed;
}
''');
      final boxed = _field(specs, 'ZfaGenerics', 'boxed');
      expect(boxed.typeKind, ContractFieldTypeKind.object);
      expect(boxed.dartTypeSource, 'ZfaBox<int>');
    },
  );

  test('field: a non-Map two-argument generic is not read as a Map', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class ZfaPair<K, V> {}

@ZorphyValue()
abstract class \$ZfaPairs {
  ZfaPair<int, String> pair;
}
''');
    final pair = _field(specs, 'ZfaPairs', 'pair');
    expect(pair.typeKind, ContractFieldTypeKind.object);
    expect(pair.dartTypeSource, 'ZfaPair<int, String>');
  });

  test(
    'field: a shadowed List or Set type keeps its spelling under an override',
    () async {
      const overriding = ZorphyContractExtractor(
        typeOverrides: {
          'ZfaShadow.listy': 'String',
          'ZfaShadow.setty': 'String',
        },
      );
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class List<T> {}

class Set<T> {}

@ZorphyValue()
abstract class \$ZfaShadow {
  List<int> listy;
  Set<int> setty;
}
''', extractor: overriding);
      final listy = _field(specs, 'ZfaShadow', 'listy');
      expect(listy.dartTypeSource, 'List<int>');
      final setty = _field(specs, 'ZfaShadow', 'setty');
      expect(setty.dartTypeSource, 'Set<int>');
    },
  );

  test(
    'field: a type-parameter field is not resolved to a same-named archetype',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaLeaf {
  String get leafId;
}

@ZorphyValue()
abstract class \$ZfaBase<ZfaLeaf> {
  ZfaLeaf get value;
}

@ZorphyValue()
abstract class \$ZfaHolder extends \$ZfaBase<\$ZfaLeaf> {}
''');
      final value = _field(specs, 'ZfaHolder', 'value');
      expect(value.typeKind, ContractFieldTypeKind.object);
      expect(value.dartTypeSource, 'ZfaLeaf');
    },
  );

  test(
    'field: a generated concrete class resolves to its annotated archetype',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaChild {
  String get name;
}

class ZfaChild extends \$ZfaChild {}

@ZorphyValue()
abstract class \$ZfaParent {
  ZfaChild child;
}
''');
      final child = _field(specs, 'ZfaParent', 'child');
      expect(child.typeKind, ContractFieldTypeKind.nestedZorphy);
      expect(child.nestedVariant, isNotNull);
    },
  );

  test(
    'field: a map key sub-field inherits the owner.field override',
    () async {
      const overriding = ZorphyContractExtractor(
        typeOverrides: {'ZfaOverride.lookup': 'int'},
      );
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaOverride {
  Map<String, int> lookup;
}
''', extractor: overriding);
      final lookup = _field(specs, 'ZfaOverride', 'lookup');
      expect(lookup.keyType!.dartTypeSource, 'int');
      expect(lookup.dartTypeSource, 'Map<int, int>');
    },
  );

  test(
    'field: a field type from another library is recorded as an extra import',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaImports {
  Future<int> pending;
}
''');
      expect(specs.single.extraImports, contains('dart:async'));
    },
  );
}
