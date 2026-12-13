import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

/// Row 54 full-branch kill set for v3_codemod.dart (specs/440).
///
/// The survivors-only sweep left 42 undetected mutants across the static
/// helpers' `==`/`!=`/`&&`/`||`/`if` boundaries. Each test below pins one
/// branch so the mutant that flips it is killed by a behavioural assertion,
/// not by an allowlist.
///
/// The round-6 group covers the 24 mutants the full runtime ladder left in
/// the alias-depth guards, `_hasExplicitSubTypes`, `_entityClasses`' node
/// predicate and BFS, the two `link` call sites, and `_hasV2Annotation`.
void main() {
  group('zorphyTypesIn / _zorphyTypes (L110, L272)', () {
    test('a null parse contributes no types (L110 == null arm)', () {
      // `unit == null` is true for an unparseable source; the `==` mutant
      // would take the `_zorphyTypes(unit)` arm and throw on null.
      expect(V3Codemod.zorphyTypesIn('class {'), isEmpty);
    });

    test('a non-annotated class contributes no types', () {
      expect(V3Codemod.zorphyTypesIn('class \$Plain {}\n'), isEmpty);
    });

    test('@Zorphy2 is recognized (L272 or-chain, Zorphy2 arm)', () {
      expect(
        V3Codemod.zorphyTypesIn('@Zorphy2\nclass \$B {}\n'),
        contains('B'),
      );
    });

    test('@ZorphySealed is recognized (L272 or-chain, Sealed arm)', () {
      expect(
        V3Codemod.zorphyTypesIn('@ZorphySealed\nclass \$C {}\n'),
        contains('C'),
      );
    });

    test('@Zorphy is recognized (L272 or-chain, Zorphy arm)', () {
      expect(V3Codemod.zorphyTypesIn('@Zorphy\nclass \$A {}\n'), contains('A'));
    });
  });

  group('entityRootsIn / _declaresId (L121, L124, L140, L160, L233-246)', () {
    test('entityRootsIn on an unparseable file is empty (L121 == null)', () {
      expect(V3Codemod.entityRootsIn('class {'), isEmpty);
    });

    test(
      'entityRootsIn finds a direct String id (L124 is! ClassDeclaration)',
      () {
        // entityRootsIn returns the RAW declaration name (`$U`), not the
        // generated concrete name — the CLI unions raw names and resolves the
        // `$` prefix later.
        expect(
          V3Codemod.entityRootsIn('class \$U { final String id; }\n'),
          contains(r'$U'),
        );
      },
    );

    test(
      'inheritanceEdgesIn on an unparseable file is empty (L140 == null)',
      () {
        expect(V3Codemod.inheritanceEdgesIn('class {'), isEmpty);
      },
    );

    test(
      'transform on an unparseable file returns it unchanged (L160 == null)',
      () {
        const src = 'class {';
        expect(V3Codemod().transform(src), src);
      },
    );

    test('a non-id field is skipped (L235 != id continue)', () {
      // A class whose only field is `name` is a value, not an entity.
      const src = '@Zorphy\nclass \$V { final String name; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyValue()'));
    });

    test(
      'a type-parameter id field is not a usable id (L238 _isTypeParameter)',
      () {
        const src = '@Zorphy\nclass \$P<I> { final I id; }\n';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('@ZorphyValue()'));
      },
    );

    test(
      'a getter id is an entity (L243-245 MethodDeclaration || isGetter)',
      () {
        const src = '@Zorphy\nclass \$G { String get id => "x"; }\n';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('@ZorphyEntity(principalKey: #id)'));
      },
    );

    test('a type-parameter getter id is not usable (L246 returnType)', () {
      const src = '@Zorphy\nclass \$GI<I> { I get id => throw 0; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyValue()'));
    });
  });

  group('_isTypeParameter (L260-262)', () {
    test('a bare type parameter is detected (L260 NamedType && == null && contains)', () {
      // `I id` in `class P<I>` — the field type is a bare type parameter.
      const src = '@Zorphy\nclass \$P<I> { final I id; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyValue()'));
    });

    test('a concrete String id is not a type parameter (L261 typeArguments == null)', () {
      const src = '@Zorphy\nclass \$S { final String id; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });
  });

  group('_collectAnnotations (L301, L305, L315)', () {
    test('a non-class declaration is skipped (L301 is! ClassDeclaration)', () {
      // An enum + a class: only the class is rewritten.
      const src =
          '@Zorphy\nenum E { a }\n@Zorphy\nclass \$C { final String id; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('@Zorphy2 on an id-less class becomes a value (L305 Zorphy2 arm)', () {
      const src = '@Zorphy2\nclass \$V { final String name; }\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyValue()'));
    });

    test('@ZorphySealed becomes a union (L315 ZorphySealed arm)', () {
      const src = '@ZorphySealed\nclass \$U {}\n';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyUnion()'));
    });
  });

  group('_hasId / _classHasId (L355, L358-374)', () {
    test('a cycle in the hierarchy terminates (L355 seen.add)', () {
      // `class $A extends B` / `class B extends $A` — malformed but must not
      // hang. Both edges resolve to a DECLARED class, so `_hasId` really
      // revisits `$A` and only the `seen` guard stops it.
      const src = '''
@Zorphy
class \$A extends B {}
@Zorphy
class B extends \$A {}
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('@ZorphyValue()'));
    });

    test(
      'a local parent with id classifies the child as entity (L358-359)',
      () {
        // `Base` is deliberately UNANNOTATED: the only `@ZorphyEntity` in the
        // output is the child's, and the assertion pins the line directly
        // above `class $Child` — so a broken local-parent walk (which would
        // leave `@ZorphyValue()` there) fails the test.
        const src = '''
@Zorphy
class \$Child extends Base {}
class Base { final String id; }
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        final lines = out.split('\n');
        final childIdx = lines.indexWhere(
          (l) => l.startsWith('class \$Child '),
        );
        expect(childIdx, greaterThan(0));
        expect(lines[childIdx - 1], '@ZorphyEntity(principalKey: #id)');
      },
    );

    test('a knownEntityRoot classifies a cross-file child (L368)', () {
      const src = '@Zorphy\nclass \$Child extends Base {}\n';
      final out = V3Codemod(
        knownTypes: V3Codemod.zorphyTypesIn(src),
        knownEntityRoots: {'Base'},
      ).transform(src);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('inheritanceEdges propagate id transitively (L369-372)', () {
      const src = '@Zorphy\nclass \$Leaf extends Middle {}\n';
      final out = V3Codemod(
        knownTypes: V3Codemod.zorphyTypesIn(src),
        knownEntityRoots: {'Root'},
        inheritanceEdges: {
          'Middle': ['Root'],
        },
      ).transform(src);
      expect(out, contains('@ZorphyEntity(principalKey: #id)'));
    });
  });

  group('_collectCodecs / _needsUnwrap (L413, L421-422, L429-444, L466-479)', () {
    test('a fromJson call is rewritten to fromWire (L413 name check)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
U decode(Map a) => U.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('U.fromWire(a)'));
    });

    test(
      'a toJson call is rewritten to toWire (L413 name check, else arm)',
      () {
        const src = '''
@Zorphy
class \$U { final String id; }
Map encode(U u) => u.toJson();
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('u.toWire()'));
      },
    );

    test('a typed-instance fromJson rewrites the receiver (L421-422)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
U decode(U u, Map a) => u.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      // The typed-instance receiver `u` is rewritten to the static type `U`.
      expect(out, contains('U.fromWire(a)'));
    });

    test('a returned fromJson gets .getOrThrow() (L439 _needsUnwrap true)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
U decode(Map a) => U.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('U.fromWire(a).getOrThrow()'));
    });

    test('a discarded fromJson keeps the BoundaryResult (L471 ExpressionStatement)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
void f(Map a) { U.fromJson(a); }
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, isNot(contains('.getOrThrow()')));
    });

    test(
      'a parenthesized discarded call keeps the result (L475 Parenthesized)',
      () {
        const src = '''
@Zorphy
class \$U { final String id; }
void f(Map a) { (U.fromJson(a)); }
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, isNot(contains('.getOrThrow()')));
      },
    );

    test(
      'a fromJson on line 0 anchors the TODO at line 0 (L429/L439 lineStart)',
      () {
        // The codec call IS the first line, so `_lineStart` has no preceding
        // newline to find: the TODO must land at offset 0, above the rewritten
        // declaration rather than somewhere later in the output.
        const src = 'U r = U.fromJson(a);\n';
        final out = V3Codemod(knownTypes: {'U'}).transform(src);
        expect(
          out.split('\n').first,
          '// TODO(trust-boundary): handle BoundaryErr',
        );
        expect(out, contains('U r = U.fromWire(a).getOrThrow();'));
      },
    );

    test('a codec call nested in another call is still rewritten (L532 visitChildren)', () {
      // `wrap(...)` is itself a MethodInvocation; the inner `U.fromJson`
      // is only collected because the visitor recurses into children.
      const src = '''
@Zorphy
class \$U { final String id; }
void f(Map a) { wrap(U.fromJson(a)); }
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('U.fromWire(a).getOrThrow()'));
    });
  });

  group('_isZorphyCall (L490, L492)', () {
    test(
      'a non-identifier receiver is untouched (L490 is! SimpleIdentifier)',
      () {
        // `getCodec().fromJson(a)` — receiver is a MethodInvocation, not a
        // SimpleIdentifier, so it must be left alone.
        const src = '''
@Zorphy
class \$U { final String id; }
decode(Map a) => getCodec().fromJson(a);
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, isNot(contains('fromWire')));
      },
    );

    test('a known-type static receiver is migrated (L492 types.contains)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
decode(Map a) => U.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('fromWire'));
    });

    test(
      'a typed-variable receiver is migrated (L492 variables.containsKey)',
      () {
        const src = '''
@Zorphy
class \$U { final String id; }
decode(U u, Map a) => u.fromJson(a);
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('fromWire'));
      },
    );

    test('an unknown receiver is untouched (L492 both false)', () {
      const src = 'decode(Map a) => Other.fromJson(a);\n';
      final out = V3Codemod(knownTypes: {'U'}).transform(src);
      expect(out, isNot(contains('fromWire')));
    });
  });

  group('_lineStart (L495, L500)', () {
    test('an offset on the first line returns 0 (L500 idx < 0)', () {
      // The codec call sits on the very first line, so `lastIndexOf('\n')`
      // finds nothing before it (`idx < 0`): lineStart is 0 and the whole
      // output is exactly the TODO followed by the rewritten declaration.
      const src = 'U r = U.fromJson(a);\n';
      final out = V3Codemod(knownTypes: {'U'}).transform(src);
      expect(
        out,
        '// TODO(trust-boundary): handle BoundaryErr\n'
        'U r = U.fromWire(a).getOrThrow();\n',
      );
    });

    test(
      'a call on a later line anchors the TODO at that line start (L500 idx+1)',
      () {
        // The call is on the third physical line, so `lastIndexOf('\n')` is
        // >= 0: lineStart must be the char AFTER that newline (idx + 1). The
        // `idx - 1` mutant points at the newline itself, so the TODO merges
        // onto the previous line and the indent is empty.
        const src =
            '@Zorphy\nclass \$U { final String id; }\n'
            'U decode(Map a) {\n'
            '  return U.fromJson(a);\n'
            '}\n';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        final lines = out.split('\n');
        final todoIdx = lines.indexWhere(
          (l) => l.contains('TODO(trust-boundary)'),
        );
        expect(lines[todoIdx], '  // TODO(trust-boundary): handle BoundaryErr');
        expect(lines[todoIdx + 1], contains('U.fromWire(a).getOrThrow()'));
      },
    );
  });

  group('_TypedVariableVisitor (L546, L560, L573, L579, L584)', () {
    test('a typed variable is recorded (L547 NamedType && contains)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
decode(U u, Map a) => u.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('fromWire'));
    });

    test('an untyped variable is not recorded (L547 type is! NamedType)', () {
      const src = '''
@Zorphy
class \$U { final String id; }
decode(dynamic u, Map a) => u.fromJson(a);
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, isNot(contains('fromWire')));
    });

    test(
      'a regular parameter is recorded (L573 visitRegularFormalParameter)',
      () {
        const src = '''
@Zorphy
class \$U { final String id; }
decode(U u, Map a) => u.fromJson(a);
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('fromWire'));
      },
    );

    test('a field formal with no type records nothing (L579 name != null)', () {
      // `Foo(this.u)` — a field formal has no type annotation; must not throw.
      const src = '''
@Zorphy
class \$U { final String id; }
class Foo {
  final U u;
  Foo(this.u);
  decode(Map a) => u.fromJson(a);
}
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('fromWire'));
    });

    test('an explicitly typed field formal is recorded (L579 '
        'visitFieldFormalParameter)', () {
      // `Holder(U this.u)` writes the type on the FORMAL while the field
      // itself is `dynamic`: only the field-formal hook can record `u`, so
      // without it `u.fromJson(a)` stays unmigrated.
      const src = '''
@Zorphy
class \$U { final String id; }
class Holder {
  final dynamic u;
  Holder(U this.u);
  decode(Map a) => u.fromJson(a);
}
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('U.fromWire(a).getOrThrow()'));
    });

    test('an explicitly typed super formal is recorded (L584 '
        'visitSuperFormalParameter)', () {
      // `Child(U super.u)` types the super formal the same way: the field in
      // `Base` is `dynamic`, so only the super-formal hook records `u`.
      const src = '''
@Zorphy
class \$U { final String id; }
class Base {
  final dynamic u;
  Base(this.u);
}
class Child extends Base {
  Child(U super.u);
  decode(Map a) => u.fromJson(a);
}
''';
      final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
          .transform(src);
      expect(out, contains('U.fromWire(a).getOrThrow()'));
    });

    test(
      'a typed variable inside a closure initializer is recorded (L556 super)',
      () {
        // The inner `U u` lives in a nested VariableDeclarationList reached
        // only by recursing into the outer declaration's initializer children.
        const src = '''
@Zorphy
class \$U { final String id; }
void f() {
  var cb = () { U u = get(); u.fromJson(a); };
}
''';
        final out = V3Codemod(knownTypes: V3Codemod.zorphyTypesIn(src))
            .transform(src);
        expect(out, contains('fromWire'));
      },
    );
  });

  group('round 6: full-ladder survivor kill set', () {
    String transform(
      String src, {
      Set<String>? knownTypes,
      Set<String>? knownEntityRoots,
      Map<String, List<String>>? inheritanceEdges,
    }) => V3Codemod(
      knownTypes: knownTypes ?? V3Codemod.zorphyTypesIn(src),
      knownEntityRoots: knownEntityRoots ?? const <String>{},
      inheritanceEdges: inheritanceEdges ?? const <String, List<String>>{},
    ).transform(src);

    test(
      'typedef nullability resolves with a positive maxAliasDepth (L301)',
      () {
        const src = '''
typedef Id = String?;
@Zorphy
class \$U { final Id id; }
''';
        expect(transform(src), contains('@ZorphyValue()'));
      },
    );

    test('a cyclic parameterized alias stops at maxAliasDepth (L337)', () {
      const src = '''
typedef A<T> = B<T>;
typedef B<U> = A<U>;
@Zorphy
class \$U { final A<int> id; }
''';
      expect(transform(src), contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('a bare alias argument resolves through the environment (L355)', () {
      const src = '''
typedef Outer<T> = Inner<T>;
typedef Inner<T> = T;
@Zorphy
class \$U { final Outer<String?> id; }
''';
      expect(transform(src), contains('@ZorphyValue()'));
    });

    test(
      'a self-referential alias resolution stops at maxAliasDepth (L357)',
      () {
        const src = '''
typedef A<T> = B<T>;
typedef B<U> = U;
@Zorphy
class \$U<T> { final A<T> id; }
''';
        expect(transform(src), contains('@ZorphyEntity(principalKey: #id)'));
      },
    );

    test('an explicitSubTypes argument makes a union base (L475/L476)', () {
      const src = '''
@Zorphy(explicitSubTypes: [A])
class \$U {}
''';
      expect(transform(src), contains('@ZorphyUnion()'));
    });

    test('@Zorphy2 local class is an entity node (L607 Zorphy2 arm)', () {
      const src = '@Zorphy2\nclass \$A { final String id; }\n';
      expect(transform(src), contains('@ZorphyEntity(principalKey: #id)'));
    });

    test('a non-zorphy annotation is not a v2 node (L607 or-chain)', () {
      const src = '''
@JsonSerializable
class J { final String name; }
@Zorphy
class \$Child extends J { final String id; }
''';
      final out = transform(src);
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyEntity(principalKey: #id)');
    });

    test('a linked no-id member demotes the whole component (L590/L591)', () {
      // The sealed member has an `id` but `_isSealed` forces `hasId` false:
      // only a BFS that walks past the direct neighbour reaches it and
      // demotes the component.
      const src = '''
@Zorphy
class \$A { final String id; }
@Zorphy
class \$B extends \$A { final String id; }
@ZorphySealed
class \$C extends \$B { final String id; }
''';
      final out = transform(src);
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$A '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyValue()');
    });

    test('a class-loop link follows the parent chain (L558)', () {
      const src = '@Zorphy\nclass \$Child extends Mid { final String id; }\n';
      final out = transform(
        src,
        knownTypes: {'Child', 'Base'},
        inheritanceEdges: {
          'Mid': ['Base'],
        },
      );
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyValue()');
    });

    test('an inheritance-edge link follows the parent chain (L563)', () {
      const src = '@Zorphy\nclass \$Child { final String id; }\n';
      final out = transform(
        src,
        knownTypes: {'Child', 'Base'},
        inheritanceEdges: {
          '\$Child': ['Mid'],
          'Mid': ['Base'],
        },
      );
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyValue()');
    });

    test('a known-type parent without id demotes its child (L509 or)', () {
      const src = '@Zorphy\nclass \$Child extends Base { final String id; }\n';
      final out = transform(
        src,
        knownTypes: {'Child', 'Base'},
        inheritanceEdges: {
          'Child': ['Base'],
        },
      );
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyValue()');
    });

    test('an unknown parent is not a node (L509 if.end)', () {
      const src = '@Zorphy\nclass \$Child extends Ghost { final String id; }\n';
      final out = transform(src);
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyEntity(principalKey: #id)');
    });

    test('a raw-\$ parent with no generated type is not a node (L514 and)', () {
      const src =
          '@Zorphy\nclass \$Child extends \$Ghost { final String id; }\n';
      final out = transform(
        src,
        inheritanceEdges: {
          'Child': ['\$Ghost'],
        },
      );
      final lines = out.split('\n');
      final idx = lines.indexWhere((l) => l.startsWith('class \$Child '));
      expect(idx, greaterThan(0));
      expect(lines[idx - 1], '@ZorphyEntity(principalKey: #id)');
    });
  });
}
