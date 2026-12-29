// TDD acceptance for the v2 -> v3 AST migration codemod (ISSUE-019, #194).
//
// The codemod must, on a representative v2 polymorphic corpus:
//   - strip every v2 preset and `generate*` boolean argument,
//   - turn `@Zorphy` on an `id`-bearing class into
//     `@ZorphyEntity(principalKey: #id)`,
//   - turn `@Zorphy` on an `id`-less class into `@ZorphyValue()`,
//   - turn `@ZorphySealed` into `@ZorphyUnion`,
//   - rewrite zorphy `.fromJson(map)` to `.fromWire(map)` with a trust-boundary
//     TODO, and `.toJson()` to `.toWire()`, while leaving unrelated
//     serializers untouched.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/migration/part_directive_cleaner.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

void main() {
  final fixtureDir = p.join('test', 'migration', 'fixtures');

  String fixture(String name) =>
      File(p.join(fixtureDir, name)).readAsStringSync();

  final corpusNames = [
    'entity_with_id.dart',
    'value_without_id.dart',
    'sealed_with_codecs.dart',
  ];

  // Mirror the CLI: collect the annotated types across all files before
  // rewriting, so `User.fromJson(...)` is recognised even in the fixture that
  // does not itself declare `$User`.
  final corpusTypes = <String>{
    for (final name in corpusNames) ...V3Codemod.zorphyTypesIn(fixture(name)),
  };
  final codemod = V3Codemod(knownTypes: corpusTypes);

  group('v3 codemod — annotations', () {
    test('id-bearing @Zorphy becomes @ZorphyEntity(principalKey: #id)', () {
      final out = codemod.transform(fixture('entity_with_id.dart'));
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@Zorphy(')));
      expect(out, isNot(contains('ZorphyPreset')));
      expect(out, isNot(contains('generateJson')));
      expect(out, isNot(contains('generatePatch')));
    });

    test('id-less @Zorphy becomes @ZorphyValue()', () {
      final out = codemod.transform(fixture('value_without_id.dart'));
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@Zorphy(')));
      expect(out, isNot(contains('generateCompareTo')));
    });

    test('@ZorphySealed becomes @ZorphyUnion', () {
      final out = codemod.transform(fixture('sealed_with_codecs.dart'));
      expect(out, contains('@ZorphyUnion('));
      expect(out, isNot(contains('@ZorphySealed')));
    });

    test('@Zorphy2 is rewritten like @Zorphy', () {
      const source = '''
@Zorphy2()
abstract class \$Legacy {
  final String id;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@Zorphy2')));
    });

    test('an id inherited from a supertype is detected', () {
      const source = '''
@Zorphy()
abstract class \$Base {
  final String id;
}

@Zorphy()
abstract class \$Child extends \$Base {
}
''';
      final out = codemod.transform(source);
      // Both annotations become entities: `$Base` declares `id` and `$Child`
      // inherits it instead of being misclassified as `@ZorphyValue()`.
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
      expect(out, isNot(contains('@Zorphy(')));
    });

    test('a generic-id param becomes @ZorphyValue(), not an entity', () {
      // Finding 2 of #274: the archetype is picked from `_hasId` alone, so a
      // class whose `id` is a TYPE PARAMETER (not a String/int key) is wrongly
      // classified as an entity. The v3 generator rejects a non-String/non-int
      // principal key (`_principalKeyProblem`), so this must be a value.
      const source = '''
@Zorphy()
abstract class \$DeleteParams<I> {
  final I id;
  final String reason;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
      expect(out, isNot(contains('@Zorphy(')));
    });

    test('a generic-id getter param also becomes @ZorphyValue()', () {
      const source = '''
@Zorphy()
abstract class \$Lookup<K> {
  K get id;
  String get label;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a nullable id getter becomes @ZorphyValue(), not an entity', () {
      // #961: a nullable id is not a usable principal key — the v3 generator
      // rejects it with ZORPHY_E001 (`_principalKeyProblem`), so the codemod
      // must not assign `principalKey: #id` to it.
      const source = '''
@Zorphy()
abstract class \$Node {
  String? get id;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
      expect(out, isNot(contains('@Zorphy(')));
    });

    test('a nullable id field becomes @ZorphyValue(), not an entity', () {
      const source = '''
@Zorphy()
abstract class \$Node {
  final String? id;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('an explicitSubTypes union base becomes @ZorphyUnion carrying its '
        'variants, variants become values', () {
      // #961: the v2 union base carries `explicitSubTypes:`; its variants
      // implement it. With a nullable (unusable) id the base is a union and
      // every variant a value, never a principal-key entity.
      const source = '''
@Zorphy(explicitSubTypes: [\$ButtonNode, \$TextNode])
abstract class \$ShadNode {
  String? get id;
}

@Zorphy()
abstract class \$ButtonNode implements \$ShadNode {}

@Zorphy()
abstract class \$TextNode implements \$ShadNode {}
''';
      final out = codemod.transform(source);
      // Acceptance #1460 item 3: the union base preserves explicitSubTypes
      // (variants are named, not dropped).
      expect(
        out,
        contains(r'@ZorphyUnion(explicitSubTypes: [$ButtonNode, $TextNode])'),
      );
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
      expect(out, isNot(contains('@ZorphyEntity')));
      expect(out, isNot(contains('@Zorphy(')));
    });

    test('a String-id class stays an entity (generic fix is narrow)', () {
      const source = '''
@Zorphy()
abstract class \$User {
  final String id;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
    });

    test(
      'a nullable typedef alias id becomes @ZorphyValue(), not an entity',
      () {
        // #966: `_declaresId` sees only the literal `?` written at the `id`
        // declaration. `Id` aliases `String?`, so the assigned principal key
        // would be nullable and the next build fails with ZORPHY_E001.
        const source = '''
@Zorphy()
abstract class \$Node {
  Id get id;
}

typedef Id = String?;
''';
        final out = codemod.transform(source);
        expect(out, contains('@ZorphyValue()'));
        expect(out, isNot(contains('@ZorphyEntity')));
      },
    );

    test('a nullable typedef alias resolves through an alias chain', () {
      const source = '''
@Zorphy()
abstract class \$Node {
  final NodeId id;
}

typedef NodeId = MaybeId;
typedef MaybeId = String?;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a non-nullable String typedef alias id stays an entity', () {
      const source = '''
@Zorphy()
abstract class \$User {
  UserId get id;
}

typedef UserId = String;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
    });

    test('a non-nullable int typedef alias id stays an entity', () {
      const source = '''
@Zorphy()
abstract class \$Row {
  final RowId id;
}

typedef RowId = int;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
    });

    test('a typedef alias made nullable at the use site is a value', () {
      const source = '''
@Zorphy()
abstract class \$Node {
  Id? get id;
}

typedef Id = String;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a nullable generic typedef alias id is a value', () {
      // #968 review: `_isNullable` skipped an alias carrying type arguments,
      // so `Nullable<String>` (which aliases `String?`) was read as
      // non-nullable and migrated to an entity with a nullable key.
      const source = '''
@Zorphy()
abstract class \$Node {
  Nullable<String> get id;
}

typedef Nullable<T> = T?;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a generic typedef alias resolves nullability through its argument '
        'substitution', () {
      const source = '''
@Zorphy()
abstract class \$Node {
  Identity<String?> get id;
}

typedef Identity<T> = T;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a non-nullable generic typedef alias id stays an entity', () {
      const source = '''
@Zorphy()
abstract class \$User {
  Identity<String> get id;
}

typedef Identity<T> = T;
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
    });

    test('a hierarchy mixing a nullable base id and a non-null child id does '
        'not migrate to mixed archetypes', () {
      // #966: the resolver rejects a subtype whose archetype differs from a
      // declared parent's (ZORPHY_E002). An entity child under a value base
      // is exactly that mix, so the linked hierarchy migrates wholly away
      // from entities.
      const source = '''
@Zorphy()
abstract class \$Base {
  String? get id;
}

@Zorphy()
abstract class \$Child extends \$Base {
  String get id;
}
''';
      final out = codemod.transform(source);
      expect(out, isNot(contains('@ZorphyEntity')));
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
    });

    test('a union base with a non-null child id keeps the hierarchy '
        'non-entity', () {
      // A `@ZorphyUnion` lowers to the value archetype, so the base may stay a
      // union while its child is a value — but the child can never be an
      // entity under it.
      const source = '''
@Zorphy(explicitSubTypes: [\$Child])
abstract class \$Base {
  String? get id;
}

@Zorphy()
abstract class \$Child extends \$Base {
  String get id;
}
''';
      final out = codemod.transform(source);
      // Acceptance #1460 item 3: the union base preserves explicitSubTypes.
      expect(out, contains(r'@ZorphyUnion(explicitSubTypes: [$Child])'));
      expect('@ZorphyValue()'.allMatches(out), hasLength(1));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a linked hierarchy where every identity is non-null stays '
        'entities', () {
      const source = '''
@Zorphy()
abstract class \$Base {
  String get id;
}

@Zorphy()
abstract class \$Child extends \$Base {}
''';
      final out = codemod.transform(source);
      // Acceptance #1460 item 3: both stay entities, but the subtype omits its
      // redundant principalKey (it inherits $Base's).
      expect('@ZorphyEntity'.allMatches(out), hasLength(2));
      expect('@ZorphyEntity(principalKey: #id)'.allMatches(out), hasLength(1));
      expect('@ZorphyEntity()'.allMatches(out), hasLength(1));
    });

    test('a sealed base with a non-null id demotes the whole hierarchy', () {
      // #968 review: `@ZorphySealed` is always lowered to `@ZorphyUnion()`,
      // which is the value archetype, but the component test only looked at
      // `hasId` — so a sealed base with an id kept its child an entity.
      const source = '''
@ZorphySealed
abstract class \$Base {
  String get id;
}

@Zorphy()
abstract class \$Child extends \$Base {
  String get id;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('@ZorphyUnion()'));
      expect(out, isNot(contains('@ZorphyEntity')));
    });

    test('a hierarchy links through an unannotated intermediate class', () {
      // #968 review: the resolver links a class to its NEAREST annotated
      // ancestor across the full supertype chain, so an unannotated `Mid`
      // cannot split the base and the child into two components.
      const source = '''
@Zorphy()
abstract class \$Base {
  String? get id;
}

class Mid extends \$Base {}

@Zorphy()
abstract class \$Child extends Mid {
  String get id;
}
''';
      final out = codemod.transform(source);
      expect(out, isNot(contains('@ZorphyEntity')));
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
    });
  });

  group('v3 codemod — codecs', () {
    test(
      '.fromJson(map) becomes .fromWire(map) with a trust-boundary TODO',
      () {
        final out = codemod.transform(fixture('sealed_with_codecs.dart'));
        expect(out, contains('.fromWire(map)'));
        expect(out, isNot(contains('.fromJson(')));
        expect(out, contains('TODO(trust-boundary): handle BoundaryErr'));
      },
    );

    test('.toJson() becomes .toWire()', () {
      final out = codemod.transform(fixture('sealed_with_codecs.dart'));
      expect(out, contains('.toWire()'));
      expect(out, isNot(contains('.toJson()')));
    });

    test('non-zorphy fromJson/toJson receivers stay untouched', () {
      const source = '''
@Zorphy()
abstract class \$User {
  final String id;
}

User decode(Map<String, Object?> map) => User.fromJson(map);
Map<String, Object?> encode(User user) => user.toJson();

final external = External.fromJson(const {});
final map = external.toJson();
''';
      final out = codemod.transform(source);
      expect(out, contains('User.fromWire(map)'));
      expect(out, contains('user.toWire()'));
      expect(out, contains('External.fromJson(const {})'));
      expect(out, contains('external.toJson()'));
      expect(out, isNot(contains('External.fromWire')));
      expect(out, isNot(contains('external.toWire')));
      // Only the zorphy call earns a trust-boundary marker.
      expect('TODO(trust-boundary)'.allMatches(out), hasLength(1));
    });

    test('two codecs on one line get one TODO at the call indentation', () {
      const source = '''
@Zorphy()
abstract class \$User {
  final String id;
}
User decode(Map a, Map b) {
  final x = User.fromJson(a), y = User.fromJson(b);
  return x;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('User.fromWire(a)'));
      expect(out, contains('User.fromWire(b)'));
      expect(out, isNot(contains('fromJson')));
      expect('TODO(trust-boundary)'.allMatches(out), hasLength(1));
      final todoLine = out
          .split('\n')
          .firstWhere((line) => line.contains('TODO(trust-boundary)'));
      expect(todoLine, startsWith('  // TODO(trust-boundary)'));
    });
  });

  group('v3 codemod — cross-file inheritance (whole-tree archetype map)', () {
    test('inherited id crosses the file boundary via known archetypes', () {
      // The CLI's first pass builds a whole-tree map: `$Entity` declares `id`
      // (entity), `$Order` inherits it across files. Both annotations must
      // become entities — the child must NOT be misclassified as a value.
      final baseTypes = V3Codemod.zorphyTypesIn(
        fixture('cross_file_base.dart'),
      );
      final childTypes = V3Codemod.zorphyTypesIn(
        fixture('cross_file_child.dart'),
      );
      final known = <String>{...baseTypes, ...childTypes};
      final entityRoots = V3Codemod.entityRootsIn(
        fixture('cross_file_base.dart'),
      );
      final codemod = V3Codemod(
        knownTypes: known,
        knownEntityRoots: entityRoots,
      );

      final out = codemod.transform(fixture('cross_file_child.dart'));
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      // The child annotation must be an entity, not a value — check the
      // annotation line, since the fixture's comment mentions `@ZorphyValue()`.
      final annotationLine = out
          .split('\n')
          .firstWhere((line) => line.startsWith('@Zorphy'));
      expect(annotationLine, contains('@ZorphyEntity(principalKey: #id)'));
      expect(annotationLine, isNot(contains('@ZorphyValue()')));
      expect(out, isNot(contains('@Zorphy(')));
    });

    test('id propagates transitively through a cross-file parent', () {
      // $Root declares `id`; $Middle (other file) implements $Root; $Leaf
      // (another file) implements $Middle. Only the edges let $Leaf stay an
      // entity instead of falling back to @ZorphyValue() (#238).
      const root = '''
@Zorphy()
abstract class \$Root {
  String get id;
}
''';
      const middle = '''
@Zorphy()
abstract class \$Middle implements \$Root {}
''';
      const leaf = '''
@Zorphy()
abstract class \$Leaf implements \$Middle {}
''';
      final edges = <String, List<String>>{
        ...V3Codemod.inheritanceEdgesIn(root),
        ...V3Codemod.inheritanceEdgesIn(middle),
        ...V3Codemod.inheritanceEdgesIn(leaf),
      };
      final codemod = V3Codemod(
        knownEntityRoots: V3Codemod.entityRootsIn(root),
        inheritanceEdges: edges,
      );

      final out = codemod.transform(leaf);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@ZorphyValue()')));
    });

    test('a local parent wins over a same-named global entity root', () {
      // Another file declares an entity `$Base` with `id`; this file declares
      // its own `$Base` WITHOUT `id`. The child must stay a value — global
      // bare-name matching must not override the local declaration (#238).
      const local = '''
@Zorphy()
abstract class \$Base {}

@Zorphy()
abstract class \$Child extends \$Base {}
''';
      const foreign = '''
@Zorphy()
abstract class \$Base {
  String get id;
}
''';
      final codemod = V3Codemod(
        knownEntityRoots: V3Codemod.entityRootsIn(foreign),
      );

      final out = codemod.transform(local);
      expect(out, isNot(contains('@ZorphyEntity(principalKey: #id)')));
      expect('@ZorphyValue()'.allMatches(out), hasLength(2));
    });
  });

  group('v3 codemod — type-correct fromWire rewrites', () {
    test('a returned fromJson call gets .getOrThrow() to keep its type', () {
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

Product decode(Map<String, Object?> map) => Product.fromJson(map);
''';
      final out = codemod.transform(source);
      expect(out, contains('Product.fromWire(map).getOrThrow()'));
      expect(out, isNot(contains('Product.fromJson')));
      // The trust-boundary TODO is retained for explicit handling.
      expect(out, contains('TODO(trust-boundary): handle BoundaryErr'));
    });

    test('an assigned fromJson call gets .getOrThrow() to keep its type', () {
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

Product load(Map<String, Object?> map) {
  final product = Product.fromJson(map);
  return product;
}
''';
      final out = codemod.transform(source);
      expect(out, contains('Product.fromWire(map).getOrThrow()'));
      expect(out, isNot(contains('Product.fromJson')));
    });

    test('an argument-position fromJson call gets .getOrThrow()', () {
      // `print(...)` takes an argument, not a discarded expression statement:
      // the result is consumed as a value, so unwrap it (#238).
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

void log(Map<String, Object?> map) {
  print(Product.fromJson(map));
}
''';
      final out = codemod.transform(source);
      expect(out, contains('print(Product.fromWire(map).getOrThrow())'));
      expect(out, isNot(contains('Product.fromJson')));
    });

    test('a discarded fromJson call keeps the BoundaryResult', () {
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

void ignore(Map<String, Object?> map) {
  Product.fromJson(map);
}
''';
      final out = codemod.transform(source);
      expect(out, contains('Product.fromWire(map);'));
      expect(out, isNot(contains('.getOrThrow()')));
    });

    test('nested value positions unwrap the BoundaryResult', () {
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

Product accept(Product p) => p;

Product nested(Map<String, Object?> map, Product fallback) {
  final a = Product.fromJson(map) ?? fallback;
  final b = true ? Product.fromJson(map) : fallback;
  final c = accept(Product.fromJson(map));
  final d = <Product>[Product.fromJson(map)];
  final e = (Product.fromJson(map)).id;
  return a;
}
''';
      final out = codemod.transform(source);
      expect(out, isNot(contains('Product.fromJson')));
      expect(
        'Product.fromWire(map).getOrThrow()'.allMatches(out),
        hasLength(5),
      );
    });

    test('a typed instance fromJson call rewrites to the static type call', () {
      // The generated `fromWire` is static, so `codec.fromWire(map)` would not
      // compile; the receiver must become the declared zorphy type (#238).
      const source = '''
@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}

Product decode(Product codec, Map<String, Object?> map) =>
    codec.fromJson(map);
''';
      final out = codemod.transform(source);
      expect(out, contains('Product.fromWire(map).getOrThrow()'));
      expect(out, isNot(contains('codec.fromWire')));
      expect(out, isNot(contains('codec.fromJson')));
    });

    test('a stale v2 json_serializable part is dropped on migration', () {
      const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'legacy.g.dart';

@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}
''';
      final out = codemod.transform(source);
      // Pure Zorphy: no other generator owns the `.g.dart`, so it is
      // rewritten onto the Zorphy part (Trap 11, #1019).
      expect(out, isNot(contains("part 'legacy.g.dart';")));
      expect(out, contains("part 'legacy.zorphy.dart';"));
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('a json_serializable part is kept for other annotated classes', () {
      const source = '''
part 'legacy.g.dart';

@JsonSerializable()
class Other {
  final int value;
}

@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}
''';
      final out = codemod.transform(source);
      // `@JsonSerializable` owns the `.g.dart`, so the Zorphy part is
      // inserted beside it (Trap 11, #1019).
      expect(out, contains("part 'legacy.g.dart';"));
      expect(out, contains("part 'legacy.zorphy.dart';"));
    });
  });

  group('v3 codemod — part directives (#249, #538)', () {
    test(
      'a correctly-named zorphy part directive survives migration (#538)',
      () {
        const source = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'product.zorphy.dart';
part 'product.g.dart';

@Zorphy(generateJson: true)
abstract class \$Product {
  String get id;
}
''';
        final out = codemod.transform(source, fileName: 'product.dart');
        // v3 requires the library's own `part '<library>.zorphy.dart';`
        // directive: the builder emits a `part of`-headed file but does not add
        // the directive itself, so stripping it breaks analysis (#538).
        expect(out, contains("part 'product.zorphy.dart';"));
        // `.g.dart` belongs to source_gen's combining builder now; a library
        // that already declares its Zorphy part leaves it alone (#1019).
        expect(out, contains("part 'product.g.dart';"));
        expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      },
    );

    test('an already-v3 file keeps its zorphy part unchanged', () {
      // The annotation is already v3 and no codec is called, so the file
      // carries no v2 construct — it is returned byte-for-byte unchanged, and
      // the mandatory zorphy part survives (#538).
      const source = '''
part 'product.zorphy.dart';
part 'product.g.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
}
''';
      final out = codemod.transform(source, fileName: 'product.dart');
      expect(out, source);
      expect(out, contains("part 'product.zorphy.dart';"));
      expect(out, contains("part 'product.g.dart';"));
    });

    test('a non-zorphy json_serializable file passes through unchanged', () {
      const source = '''
part 'other.g.dart';

@JsonSerializable()
class Other {
  final int value;
}
''';
      expect(codemod.transform(source), source);
    });

    test(
      'the cleaner reports only the stale zorphy parts the CLI must delete',
      () {
        const source = '''
part 'a.zorphy.dart';
part 'b.zorphy.dart';
part 'a.g.dart';

@Zorphy()
abstract class \$A {}
''';
        final result = PartDirectiveCleaner.clean(
          PartDirectiveCleanArg(source: source, libraryFileName: 'a.dart'),
        );
        // `a.zorphy.dart` is the library's own part — kept, not reported. Only
        // the differently-named `b.zorphy.dart` is stale and deleted (#538).
        expect(result.removedZorphyParts, ['b.zorphy.dart']);
        // A `.zorphy.dart` part exists, so `.g.dart` is another generator's
        // and is left untouched (#1019).
        expect(result.removedJsonParts, isEmpty);
        expect(result.restoredJsonPart, isNull);
        expect(result.restoredZorphyPart, isNull);
        expect(result.changed, isTrue);
      },
    );

    test('a stale differently-named zorphy part is replaced with the correct '
        'name (#538)', () {
      const source = '''
part 'legacy.zorphy.dart';

@Zorphy()
abstract class \$A {}
''';
      final result = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source, libraryFileName: 'a.dart'),
      );
      expect(result.removedZorphyParts, ['legacy.zorphy.dart']);
      expect(result.restoredZorphyPart, 'a.zorphy.dart');
      expect(result.source, contains("part 'a.zorphy.dart';"));
      expect(result.source, isNot(contains('legacy')));
    });

    test('a file with its own @JsonSerializable classes keeps one clean json '
        'part and gains the zorphy part', () {
      const source = '''
part 'legacy.g.dart';
part 'legacy.g.dart';

@JsonSerializable()
class Other {
  final int value;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
}
''';
      final result = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source, libraryFileName: 'product.dart'),
      );
      expect(result.restoredJsonPart, 'product.g.dart');
      expect(result.restoredZorphyPart, 'product.zorphy.dart');
      final out = result.source;
      expect(out, isNot(contains('legacy')));
      expect("part '".allMatches(out), hasLength(2));
      expect(out, contains("part 'product.zorphy.dart';"));
      expect(out, contains("part 'product.g.dart';"));
    });

    test('the restored json part reuses the removed URI without a name', () {
      const source = '''
part 'legacy.g.dart';

@JsonSerializable()
class Other {}

@ZorphyEntity(principalKey: #id)
abstract class \$Product {
  String get id;
}
''';
      final result = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source),
      );
      expect(result.restoredJsonPart, 'legacy.g.dart');
      expect(result.restoredZorphyPart, 'legacy.zorphy.dart');
      expect(result.source, contains("part 'legacy.g.dart';"));
    });

    test('a removed directive takes its trailing newline with it', () {
      // A PartDirective's `end` is its `;`, not the line end: without
      // consuming the newline the migrated library keeps a stray blank line
      // where every part used to sit (#257 review). The `.g.dart` is
      // rewritten to the Zorphy part, isolating the newline-consumption
      // behavior.
      const source =
          "part 'a.g.dart';\n\n@ZorphyEntity()\nabstract class \$A {}\n";
      final out = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source),
      ).source;
      // The `.g.dart` is rewritten to the Zorphy part, and its trailing
      // newline is consumed as one unit.
      expect(out, contains("part 'a.zorphy.dart';"));
      expect(out, isNot(contains("part 'a.g.dart';")));
      expect(out, startsWith("\npart 'a.zorphy.dart';\n@ZorphyEntity()"));
    });

    test('a CRLF trailing newline is consumed as one unit', () {
      const source =
          "part 'a.g.dart';\r\n@ZorphyEntity()\r\nabstract class \$A {}\r\n";
      final out = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source),
      ).source;
      expect(out, contains("part 'a.zorphy.dart';"));
      expect(out, isNot(contains("part 'a.g.dart';")));
    });

    test('a trailing comment is not swallowed with the directive', () {
      // A stale zorphy part is removed (and the correct name re-inserted), but
      // a trailing comment on the removed line survives (#257 review).
      const source = "part 'stale.zorphy.dart'; // keep me\nclass A {}\n";
      final out = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source, libraryFileName: 'a.dart'),
      ).source;
      expect(out, contains('// keep me'));
      expect(out, isNot(contains('stale')));
      expect(out, contains("part 'a.zorphy.dart';"));
    });

    test('an unparseable file is returned unchanged', () {
      const source = 'class {';
      final result = PartDirectiveCleaner.clean(
        PartDirectiveCleanArg(source: source),
      );
      expect(result.changed, isFalse);
      expect(result.source, source);
      expect(codemod.transform(source), source);
    });
  });

  group('v3 codemod — whole-corpus invariants', () {
    test('no v2 preset or generate* toggle survives anywhere', () {
      for (final name in corpusNames) {
        final out = codemod.transform(fixture(name));
        expect(out, isNot(matches(RegExp(r'ZorphyPreset'))), reason: name);
        expect(out, isNot(matches(RegExp(r'generate[A-Z]\w*'))), reason: name);
        expect(out, isNot(contains('@ZorphySealed')), reason: name);
      }
    });

    test('a file with no v2 constructs is returned unchanged', () {
      const clean = 'void main() { print("hi"); }\n';
      expect(codemod.transform(clean), clean);
    });
  });
}
