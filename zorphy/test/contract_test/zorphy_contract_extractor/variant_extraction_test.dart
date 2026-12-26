// Mirrored asserting test for
// `lib/src/contract_test/zorphy_contract_extractor/variant_extraction.dart`
// (AGENTS.md §3.9): the variant/union logic (`_unionMembers`, `_unionVariants`,
// `_variant`, `_nestedVariant`) moved there in the #1347 split. Each test
// drives `ZorphyContractExtractor.extractFromLibrary`, the public entry, so the
// moved logic is pinned exactly as it was inline in the facade.
@Timeout(Duration(minutes: 3))
library;

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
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

void main() {
  test('variant: a union keeps explicitSubTypes first, then in-library \$ implementers', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(explicitSubTypes: [\$ZfaCircle, \$ZfaSquare])
abstract class \$ZfaShape {
}

// A non-listed in-library implementer declared first: a library-order
// inference would surface it before the explicit members.
final class \$ZfaTriangle implements \$ZfaShape {
  double get base;
}

final class \$ZfaCircle implements \$ZfaShape {
  double get radius;
}

final class \$ZfaSquare implements \$ZfaShape {
  double get side;
}
''');
    final shape = specs.singleWhere((s) => s.archetypeName == 'ZfaShape');
    expect(shape.kind, ZorphyArchetypeKind.union);
    // The variant list is the union members; assert via the extracted variants.
    final names = shape.variants.map((v) => v.concreteClassName).toList();
    // explicitSubTypes first (Circle, Square), then the inferred implementer
    // (Triangle) — not library order, since Triangle is declared first but
    // still listed last.
    expect(names, ['ZfaCircle', 'ZfaSquare', 'ZfaTriangle']);
  });

  test(
    'variant: a union field samples its first concrete member, not the union',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(explicitSubTypes: [\$ZfaCircle, \$ZfaSquare])
abstract class \$ZfaShape {
}

final class \$ZfaCircle implements \$ZfaShape {
  double get radius;
}

final class \$ZfaSquare implements \$ZfaShape {
  double get side;
}

@ZorphyValue()
abstract class \$ZfaOwner {
  \$ZfaShape shape;
}
''');
      final shapeField = specs
          .singleWhere((s) => s.archetypeName == 'ZfaOwner')
          .variants
          .single
          .fields
          .firstWhere((f) => f.name == 'shape');
      expect(shapeField.typeKind, ContractFieldTypeKind.nestedZorphy);
      // The union samples a concrete member (ZfaCircle, the first), so the
      // nested variant is a concrete variant, not the union itself.
      expect(shapeField.nestedVariant, isNotNull);
      expect(shapeField.nestedVariant!.concreteClassName, 'ZfaCircle');
    },
  );

  test('variant: explicitSubTypes are ordered before inferred implementers and generics are skipped', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(explicitSubTypes: [\$ZfaB])
abstract class \$ZfaU {
}

// An inferred implementer declared before the explicit member: a
// library-order inference would surface it before ZfaB.
final class \$ZfaC implements \$ZfaU {
  int get c;
}

// Generic implementer: skipped (no type arguments in the wire).
final class \$ZfaGen<T> implements \$ZfaU {
  T get value;
}

final class \$ZfaB implements \$ZfaU {
  int get b;
}
''');
    final u = specs.singleWhere((s) => s.archetypeName == 'ZfaU');
    final names = u.variants.map((v) => v.concreteClassName).toList();
    // explicit [ZfaB] is not declaration order (C is declared first), so a
    // library-order inference would yield [ZfaC, ZfaB] and fail here.
    expect(names, ['ZfaB', 'ZfaC']);
    expect(names.contains('ZfaGen'), isFalse, reason: 'generics are skipped');
  });

  test('variant: reports a union member collision by simple name instead of dropping it', () async {
    // Two distinct classes sharing the simple name $ZfaFoo in different
    // libraries, both named explicitly: the name-only dedupe used to drop
    // the second silently; the extractor must report the collision.
    const sources = <String, String>{
      'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
      'collision|lib/a.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class \$ZfaFoo {
  int get onlyInA;
}
''',
      'collision|lib/b.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class \$ZfaFoo {
  int get onlyInB;
}
''',
      'collision|lib/union.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'a.dart' as a;
import 'b.dart' as b;

@ZorphyUnion(explicitSubTypes: [a.\$ZfaFoo, b.\$ZfaFoo])
abstract class \$ZfaShape {
}
''',
    };
    const extractor = ZorphyContractExtractor();
    await resolveSources<void>(sources, (Resolver resolver) async {
      final library = await resolver.libraryFor(
        AssetId('collision', 'lib/union.dart'),
        allowSyntaxErrors: true,
      );
      expect(
        () => extractor.extractFromLibrary(library),
        throwsA(isA<StateError>()),
      );
    });
  });

  test(
    'variant: a discriminator key override and the default kind are honoured',
    () async {
      final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(discriminator: 'type', explicitSubTypes: [\$ZfaA])
abstract class \$ZfaTagged {
}

final class \$ZfaA implements \$ZfaTagged {
  int get a;
}

@ZorphyValue()
abstract class \$ZfaPlain {
  int get x;
}
''');
      final tagged = specs.singleWhere((s) => s.archetypeName == 'ZfaTagged');
      expect(tagged.discriminatorKey, 'type');
      final plain = specs.singleWhere((s) => s.archetypeName == 'ZfaPlain');
      expect(plain.kind, ZorphyArchetypeKind.value);
      expect(plain.discriminatorKey, 'kind', reason: 'defaults to kind');
    },
  );

  test('variant: a cyclic union member does not infinitely expand', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyUnion(explicitSubTypes: [\$ZfaNode])
abstract class \$ZfaTree {
}

@ZorphyValue()
abstract class \$ZfaNode {
  String get id;
  \$ZfaTree? next;
}
''');
    final tree = specs.singleWhere((s) => s.archetypeName == 'ZfaTree');
    expect(tree.kind, ZorphyArchetypeKind.union);
    expect(tree.variants, hasLength(1));
    expect(tree.variants.single.concreteClassName, 'ZfaNode');
    // The self-referential `next` keeps its shape but not its expansion.
    final next = tree.variants.single.fields.firstWhere(
      (f) => f.name == 'next',
    );
    expect(next.typeKind, ContractFieldTypeKind.nestedZorphy);
    expect(next.nestedVariant, isNull);
  });

  test('variant: entity and value kinds are distinguished and variants hold fields', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity()
abstract class \$ZfaEntity {
  String get id;
}

@ZorphyValue()
abstract class \$ZfaValue {
  int get count;
}
''');
    final entity = specs.singleWhere((s) => s.archetypeName == 'ZfaEntity');
    expect(entity.kind, ZorphyArchetypeKind.entity);
    expect(entity.variants.single.fields.map((f) => f.name), ['id']);
    final value = specs.singleWhere((s) => s.archetypeName == 'ZfaValue');
    expect(value.kind, ZorphyArchetypeKind.value);
    expect(value.variants.single.fields.map((f) => f.name), ['count']);
  });
}
