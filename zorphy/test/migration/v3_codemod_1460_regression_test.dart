// Regression tests for issue #1460 — V3Codemod AST rewriting bugs.
//
// Each test targets one acceptance item of the issue and fails on the
// unfixed tree for the reported reason, then passes after the fix:
//
//  1. $$ stripped by only one $          -> _generatedName / isNode
//  2. prefixed annotations skipped        -> _annotationName everywhere
//  3. invalid id / generic misclassification -> _declaresId + explicitSubTypes
//                                                + omit redundant principalKey
//  5. scope-blind codec rewriter          -> _CodecRewriter (replaces the flat
//                                               _CodecVisitor / _TypedVariableVisitor)
//                                               / _isZorphyCall / v2 API TODOs
//                                               / deterministic span sort
//
// The @JsonKey option mapping (#4) lives in codemod_json_key_test.dart and the
// same-package package:-URI resolution (#5) in migrate_v3_runner_test.dart.
//
// Fixtures use raw strings (r'''...''') so `$` is literal; a `$$` in a normal
// string would be parsed as interpolation and is a syntax error.
import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

void main() {
  const codemod = V3Codemod();

  group('issue 1460 - double-dollar stripping (#1)', () {
    test(
      'zorphyTypesIn strips every leading dollar (double-dollar Foo -> Foo)',
      () {
        expect(V3Codemod.zorphyTypesIn(r'@Zorphy() class $$Foo {}'), {'Foo'});
      },
    );

    test('generatedArchetypeTypesIn strips every leading dollar '
        '(double-dollar Foo -> Foo)', () {
      expect(V3Codemod.generatedArchetypeTypesIn(r'@Zorphy() class $$Foo {}'), {
        'Foo',
      });
    });

    test('a single dollar still strips to the bare name (no regression)', () {
      expect(V3Codemod.zorphyTypesIn(r'@Zorphy() class $Foo {}'), {'Foo'});
      expect(V3Codemod.zorphyTypesIn(r'@Zorphy() class Foo {}'), {'Foo'});
    });

    test('a double-dollar generated type feeds cross-file linking as the bare '
        'name (isNode + _generatedName)', () {
      // The tree-wide pass saw `class $$Base` (a generated zorphy type): the
      // scan must yield the bare 'Base' (not '$Base')...
      expect(V3Codemod.zorphyTypesIn(r'@Zorphy() class $$Base {}'), {'Base'});
      // ...and a file extending the non-local $$Base must still link it as a
      // node, with the subtype inheriting the root's key (no redundant
      // principalKey re-emitted).
      final codemod = V3Codemod(
        knownTypes: {'Base'},
        knownEntityRoots: {r'$$Base'},
        inheritanceEdges: {
          r'$$Child': [r'$$Base'],
        },
      );
      final out = codemod.transform(
        r'@Zorphy() class $$Child extends $$Base {}',
      );
      expect(out, contains(r'@ZorphyEntity()'));
      expect(out, isNot(contains('@ZorphyEntity(principalKey: #id)')));
    });
  });

  group('issue 1460 - prefixed annotations (#2)', () {
    test('a prefixed @z.Zorphy2 migrates to the prefixed v3 entity', () {
      final out = codemod.transform(r'''
import 'package:zorphy/zorphy.dart' as z;

@z.Zorphy2()
class $User {
  String get id;
}
''');
      expect(out, contains('@z.ZorphyEntity(principalKey: #id)'));
      expect(out, isNot(contains('@z.Zorphy2')));
    });

    test('a prefixed @z.ZorphySealed migrates to the prefixed union', () {
      final out = codemod.transform(r'''
import 'package:zorphy/zorphy.dart' as z;

@z.ZorphySealed
abstract class $Base {
  String get id;
}
''');
      expect(out, contains('@z.ZorphyUnion()'));
      expect(out, isNot(contains('@z.ZorphySealed')));
    });

    test('a prefixed member annotation keeps its options', () {
      // @z.ZorphyField must not be read as a bare annotation that drops
      // options (the option mapping itself is covered in the json_key pair).
      final out = codemod.transform(r'''
import 'package:zorphy/zorphy.dart' as z;

@z.Zorphy2()
class $User {
  @z.ZorphyField(wireName: 'n')
  final String n;
}
''');
      expect(out, contains("@z.ZorphyField(wireName: 'n')"));
    });
  });

  group('issue 1460 - id classification (#3)', () {
    test('a DateTime id is not an entity principal key (ZORPHY_E001)', () {
      final out = codemod.transform(r'''
@Zorphy()
class $Order {
  DateTime get id;
}
''');
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity(principalKey: #id)')));
    });

    test('a generic class is not an entity principal key (ZORPHY_E009)', () {
      final out = codemod.transform(r'''
@Zorphy()
class $Box<T> {
  String get id;
}
''');
      expect(out, contains('@ZorphyValue()'));
      expect(out, isNot(contains('@ZorphyEntity(principalKey: #id)')));
    });

    test('a String id on a non-generic class is still an entity', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String get id;
}
''');
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test(
      'an explicitSubTypes union base carries the variants (not dropped)',
      () {
        final out = codemod.transform(r'''
@Zorphy(explicitSubTypes: [$Cat, $Dog])
abstract class $Animal {
  String get id;
}

@Zorphy()
class $Cat extends $Animal {}

@Zorphy()
class $Dog extends $Animal {}
''');
        expect(out, contains('@ZorphyUnion(explicitSubTypes:'));
        expect(out, isNot(contains('@ZorphyEntity(principalKey: #id)')));
      },
    );

    test('a subtype omits the redundant principalKey (inherits it)', () {
      final out = codemod.transform(r'''
@Zorphy()
abstract class $Base {
  String get id;
}

@Zorphy()
class $Child extends $Base {
  String get id;
}
''');
      // The root declares the key once; the subtype inherits it.
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      expect('@ZorphyEntity(principalKey: #id)'.allMatches(out), hasLength(1));
      expect(out, contains('@ZorphyEntity()'));
    });
  });

  group('issue 1460 - scope-aware codec rewriter (#5)', () {
    test('a same-named local in an unrelated function is not rewritten', () {
      final out = codemod.transform(r'''
@Zorphy()
class $Product {
  String toJson() => '';
}

String encode(Product item) => item.toJson();

String encodeWrong(String item) => item.toJson();
''');
      // The Product-typed item is rewritten; the String-typed `item` in the
      // other function is not (the flat map must not leak across scopes).
      expect(out, contains('item.toWire()'));
      expect(out, contains('String encodeWrong(String item) => item.toJson()'));
      expect(out, isNot(contains('encodeWrong(String item) => item.toWire()')));
    });

    test('an inferred receiver from fromJson is rewritten', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
}

String f(Map m) {
  final u = User.fromJson(m);
  return u.toJson();
}
''');
      expect(out, contains('User.fromWire(m)'));
      expect(out, contains('u.toWire()'));
    });

    test('a prefixed static receiver is rewritten', () {
      final out = codemod.transform(r'''
import 'package:zorphy/zorphy.dart' as p;

@p.Zorphy2()
class $User {
  String toJson() => '';
}

String f(Map m) {
  final u = p.User.fromJson(m);
  return u.toJson();
}
''');
      expect(out, contains('p.User.fromWire(m)'));
      expect(out, contains('u.toWire()'));
    });

    test('a this.field receiver is rewritten', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
  String dump() => this.user.toJson();
  late final User user;
}
''');
      expect(out, contains('this.user.toWire()'));
    });

    test('a nullable receiver is rewritten', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
}

String f(User? user) => user?.toJson() ?? '';
''');
      expect(out, contains('user?.toWire()'));
    });

    test('a tear-off is rewritten', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
}

String f(User user) {
  final g = user.toJson;
  return g();
}
''');
      expect(out, contains('user.toWire'));
      expect(out, isNot(contains('user.toJson')));
    });

    test('unmigratable v2 APIs emit a TODO instead of being silent', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
  String toJsonLean() => '';
  String patchWithX(String p) => '';
  int compareToX(String o) => 0;
  void changeToX(String o) {}
}

String f(User user, XPatch p) {
  user.toJson();
  user.toJsonLean();
  user.patchWithX('p');
  user.compareToX('o');
  user.changeToX('o');
  return XPatch.create(p).toString();
}
''');
      expect(out, contains('TODO'));
      expect(out, contains('toJsonLean'));
      expect(out, contains('patchWithX'));
      expect(out, contains('compareToX'));
      expect(out, contains('changeToX'));
      expect(out, contains('XPatch.create'));
      // The normal codec method is still rewritten, not turned into a TODO.
      expect(out, contains('toWire'));
    });
  });

  group('issue 1460 - deterministic span order (#5)', () {
    test(
      'a line-start typed receiver fromJson is not corrupted by the TODO',
      () {
        // The receiver rewrite (`u` -> `Product`) and the trust-boundary TODO
        // insertion both start at the line start here (the statement is not
        // indented); the deterministic (start, end) sort must apply the
        // replacement before the insertion so the output is not mangled.
        final out = codemod.transform(r'''
@Zorphy()
class $Product {
  String toJson() => '';
}

String f(Product u, Map m) {
u.fromJson(m);
return u.toJson();
}
''');
        expect(
          out,
          contains('Product.fromWire(m)'),
        ); // discarded: no getOrThrow
        expect(out, contains('u.toWire()'));
        expect(out, contains('TODO(trust-boundary)'));
        // The line-start receiver replacement and the TODO insertion did not
        // corrupt each other (deterministic span order).
        expect(out, isNot(contains('Product.fromWire(m).getOrThrow()')));
      },
    );
  });
}
