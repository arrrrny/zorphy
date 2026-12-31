// Paired test for zorphy/lib/src/emission/json_pointer_emitter.dart: the
// subtype read/write fallbacks and the rebuild wildcard.
//
// The locality-dependent cases pass `localQualNames` explicitly — the PR did
// not previously, so the open-parent fallback had no direct emitter assertion
// (review finding #1391): a cross-library descendant must keep a write
// fallback (the part cannot rebuild a receiver it cannot name), while a
// fully-local hierarchy stays an exhaustive switch with no fallback.

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _node(
  String className, {
  String lib = 'test.dart',
  bool concreteLeaf = true,
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool? sealedRoot,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: '$lib#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: sealedRoot ?? !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: const [],
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

/// Renders every `resolvePath` the emitter produces inside a probe class.
String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs([
  Class((c) {
    c.name = '_Probe';
    c.methods.addAll(JsonPointerEmitter(ir).resolvePathMethods().values);
  }),
]);

/// Renders with an explicit locality set (this part can only name these
/// leaves), pinning the locality-dependent fallback behaviour.
String _renderWithLocal(PolymorphicIr ir, Set<String> localQualNames) =>
    ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.methods.addAll(
          JsonPointerEmitter(
            ir,
            localQualNames: localQualNames,
          ).resolvePathMethods().values,
        );
      }),
    ]);

void main() {
  test('a pruned generic leaf keeps the subtype read/write fallbacks', () {
    // `id` is carried only by `Inner`, so the lens dispatches on the subtype;
    // the generic `Gen<T>` is a possible receiver with no arm, so the switch
    // expressions are non-exhaustive without the fallbacks.
    final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
    final generic = _node(r'$Gen', typeParameters: ['T']);
    final root = _node(
      r'$Hub',
      concreteLeaf: false,
      directSubTypes: [inner, generic],
    );

    final code = _render(_ir([root]));

    expect(code, contains('Inner _node => _node.id'));
    expect(code, contains('_ => null'));
    expect(
      code,
      contains('Inner _node => _node.copyWith(id: value as String)'),
    );
    expect(code, contains('_ => root'));
  });

  test('a fully covered generic-free hierarchy omits the fallbacks', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _render(_ir([root]));

    expect(
      code,
      contains('Click _node => _node.copyWith(id: value as String)'),
    );
    expect(
      code,
      contains('Hover _node => _node.copyWith(id: value as String)'),
    );
    expect(code, isNot(contains('_ => root')));
  });

  test('a foreign receiver still throws (locality gap retained, #1391)', () {
    // The fix narrows the throw to FOREIGN (locality) omissions; a cross-library
    // receiver this part cannot name must still refuse loudly (not no-op).
    final local = _node(
      r'$Local',
      lib: 'a.dart',
      fields: [_fld('id', 'String')],
    );
    final foreign = _node(
      r'$Foreign',
      lib: 'b.dart',
      fields: [_fld('id', 'String')],
    );
    final root = _node(
      r'$Root',
      concreteLeaf: false,
      directSubTypes: [local, foreign],
      allConcreteLeaves: [local, foreign],
      fields: [_fld('id', 'String')],
    );
    final code = _renderWithLocal(_ir([root]), {
      root.qualifiedName,
      local.qualifiedName,
    });
    expect(code, contains('cannot rebuild a receiver this part cannot name'));
  });

  test('a fully local hierarchy with localQualNames stays exhaustive (no fallback)', () {
    final click = _node(r'$Click', fields: [_fld('id', 'String')]);
    final hover = _node(r'$Hover', fields: [_fld('id', 'String')]);
    final root = _node(
      r'$UiEvent',
      concreteLeaf: false,
      directSubTypes: [click, hover],
      allConcreteLeaves: [click, hover],
      fields: [_fld('id', 'String')],
    );

    final code = _renderWithLocal(_ir([root]), {
      click.qualifiedName,
      hover.qualifiedName,
    });

    // Every leaf is local and the switch is exhaustive: no write-fallback arm
    // (`_ => root` / `_ => throw`) is emitted, so a write dispatches to the
    // exact leaf. The pointer switch's own `_ => null` default is not a write
    // fallback and is expected (review finding #1391).
    expect(code, isNot(contains('_ => root')));
    expect(code, isNot(contains('_ => throw')));
  });

  test('a cross-library descendant keeps a write fallback when localQualNames is set', () {
    // The root is local; one leaf is foreign (another library). A visible-field
    // write must not silently return the foreign receiver unchanged — the part
    // emits a fallback that refuses to rebuild what it cannot name
    // (review finding #1391: no silent data loss).
    final square = _node(r'$Square', fields: [_fld('color', 'String')]);
    final circle = _node(
      r'$Circle',
      fields: [_fld('color', 'String')],
      lib: 'other.dart',
    );
    final root = _node(
      r'$Shape',
      concreteLeaf: false,
      directSubTypes: [square, circle],
      allConcreteLeaves: [square, circle],
      fields: [_fld('color', 'String')],
    );

    final code = _renderWithLocal(_ir([root]), {square.qualifiedName});

    // The foreign leaf has no arm in this part, so the write has a fallback
    // that throws instead of silently no-op'ing.
    expect(code, contains('throw StateError'));
  });

  test('a covariant-narrowed field casts each arm to the leaf declaration', () {
    // `Dog` narrows the inherited nullable `pet` from `Animal?` to `Dog?`, so
    // the `Dog` arm's `copyWith` takes `Dog?` while the lens value is
    // `Object?`: the arm needs its own cast, not the root's (arrrrny/zorphy#1239).
    final dog = _node(r'$Dog', fields: [_fld('pet', 'Dog?')]);
    final root = _node(
      r'$Animal',
      concreteLeaf: false,
      directSubTypes: [dog],
      allConcreteLeaves: [dog],
      fields: [_fld('pet', 'Animal?')],
    );

    final code = _render(_ir([root]));

    expect(code, contains('Dog _node => _node.copyWith(pet: value as Dog?)'));
    expect(code, isNot(contains('value as Animal?')));
  });

  // Regression for arrrrny/zorphy#1552: pointerConstFields emitted the
  // wireName verbatim, so a field wireName containing '/' or '~' produced a
  // pointer constant that collided with nested pointers and broke the RFC 6901
  // round-trip. Both constants and the resolver coupling are asserted here:
  // the same constant name must be declared with the escaped value AND used as
  // the switch arm key and the lens path, so an escaped pointer '/a~1b' matches.
  test(
    'pointerConstFields RFC-6901-escapes wireNames with / and ~ (#1552)',
    () {
      final node = _node(
        r'$Ev',
        fields: [
          ZorphyFieldIr(name: 'plain', type: 'String'),
          ZorphyFieldIr(name: 'slash', type: 'String', wireName: 'a/b'),
          ZorphyFieldIr(name: 'tilde', type: 'String', wireName: 'c~d'),
        ],
      );

      final emitter = JsonPointerEmitter(_ir([node]));
      final joined = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_Probe';
          c.fields.addAll(emitter.pointerConstFields().values.expand((l) => l));
        }),
      ]);

      expect(joined, contains("'/a~1b'"));
      expect(joined, contains("'/c~0d'"));
      // An unescaped field name is emitted unchanged.
      expect(joined, contains("'/plain'"));
    },
  );

  test('resolvePath round-trips escaped pointers via the same constants (#1552)', () {
    final node = _node(
      r'$Ev',
      fields: [ZorphyFieldIr(name: 'slash', type: 'String', wireName: 'a/b')],
    );
    final emitter = JsonPointerEmitter(_ir([node]));

    // Render the constants and the resolver in ONE class, mirroring production:
    // the arm key and the lens path must be the constant whose value is
    // escaped, so the generated resolver matches an escaped pointer.
    final code = ZorphyEmitter().emitSpecs([
      Class((c) {
        c.name = '_Probe';
        c.fields.addAll(emitter.pointerConstFields().values.expand((l) => l));
        c.methods.addAll(emitter.resolvePathMethods().values);
      }),
    ]);

    final match = RegExp(r"static const String (\w+Pointer) = '/a~1b';")
        .firstMatch(code);
    expect(match, isNotNull, reason: 'escaped constant missing:\n$code');
    final name = match!.group(1)!;
    expect(code, contains('$name => ZorphyLens'), reason: 'arm key:\n$code');
    expect(code, contains('path: $name'), reason: 'lens path:\n$code');
    // The unescaped pointer must never be emitted as a pointer literal.
    expect(code, isNot(contains("'/a/b'")));
  });

  // #1670 — mutation-survivor killers for the JSON-pointer emitter. Each test
  // pins an emitted shape that a cheap-rung mutant would change, so a re-sweep
  // goes green instead of reporting survivors. Ported from the #1599 kill
  // tests (arrrrny/zorphy#1599), which were never merged to master; adapted to
  // this file's `_node` helper (`archetype`/`sealedRoot` params).
  group('#1670 — json-pointer emitter mutation survivors', () {
    test('a subtype-only field gets a pointer constant declared for its owner', () {
      // allocatePointerConstNames(memberNames, fieldNames, className): swapping
      // the two key sets (mutant at the pointerConstFields call site) drops the
      // subtype-only key `extra` from the owner's constant map.
      final s = _node(r'$S', fields: [_fld('extra', 'String')]);
      final r = _node(
        r'$R',
        concreteLeaf: false,
        directSubTypes: [s],
        allConcreteLeaves: [s],
        fields: [_fld('id', 'String')],
      );
      final ep = JsonPointerEmitter(_ir([r]));
      final ownerConsts = ep.pointerConstNames()['test.dart#${r'$R'}']!;
      expect(ownerConsts['extra'], 'extraPointer');
      expect(ownerConsts['id'], 'idPointer');
    });

    test('a subtype-only field is referenced by its constant in the resolver', () {
      // The _constNames call site swaps the key sets (mutant), so the resolver
      // emits a null arm key for the subtype-only field instead of extraPointer.
      final s = _node(r'$S', fields: [_fld('extra', 'String')]);
      final r = _node(
        r'$R',
        concreteLeaf: false,
        directSubTypes: [s],
        allConcreteLeaves: [s],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([r]));
      expect(code, contains('extraPointer => ZorphyLens<R, Object?>'));
    });

    test('a nested field emits an RFC 6901 /field/ descent head', () {
      // The nested delegation head is the string '/<field>/'; the arithmetic
      // mutants rewrite it to '*<field>/' or '/<field>*'.
      final inner = _node(r'$Inner', fields: [_fld('v', 'String')]);
      final outer = _node(
        r'$Outer',
        fields: [_fld('inner', 'Inner')],
        directSubTypes: const [],
        allConcreteLeaves: const [],
      );
      final code = _render(_ir([outer, inner]));
      expect(code, contains('/inner/'));
    });

    test('a non-intent intermediate does not unseal the dispatch (no read fallback)', () {
      // _hasUnsealedDispatch must stay false for a non-intent, non-leaf,
      // non-sealed-root node; the ==/!=/&& mutants and the negation mutants
      // flip it true and inject a read fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      // mid's own read (node-side mutants) and root's read through the child
      // loop (child-side mutants) must stay exhaustive for the covered field:
      // no read closure may carry a `_ => null` fallback after its last arm.
      expect(code, contains('L1 _node => _node.tag'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
        reason: 'a non-intent intermediate must not unseal the dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root intermediate unseals the dispatch', () {
      // The intent case must keep the read fallback; the ==/!=/&& negation
      // mutants drop it.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason:
            'an intent non-leaf non-sealed-root node must unseal the dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root root unseals its own dispatch (node loop)', () {
      // The intent node as the IR root: its own read is driven by the node
      // loop, and its entity-leaf children mean the child loop adds nothing,
      // so dropping the node-loop condition drops the fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason: 'an intent non-leaf non-sealed-root root must unseal its own dispatch',
      );
    });

    test('an intent non-leaf non-sealed-root child unseals the parent (child loop)', () {
      // The child carries the same fields as its leaves (no subtype-only field
      // of its own), so its own read has no fallback to mask the child loop;
      // the parent's covered read is driven solely by the child loop.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: false,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(
        code,
        contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null')),
        reason:
            'an intent non-leaf non-sealed-root child must unseal the parent',
      );
    });

    test('an intent sealed root is not an unsealed dispatch (no read fallback)', () {
      // A sealed root that is intent is not an unsealed dispatch; the inverted
      // inner-condition mutants wrongly add a fallback.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('tag', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        sealedRoot: true,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.tag'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
        reason: 'an intent sealed root is not an unsealed dispatch',
      );
    });

    test(
      'a clean covered hierarchy has no read fallback (wildcard predicate)',
      () {
        // _needsWildcard must be false when no dispatch is unsealed, no generic
        // leaf is omitted and no parent is open; the ||-negation mutants at the
        // _needsWildcard return flip it true and inject a read fallback.
        final l1 = _node(
          r'$L1',
          fields: [_fld('id', 'String'), _fld('tag', 'String')],
        );
        final l2 = _node(
          r'$L2',
          fields: [_fld('id', 'String'), _fld('tag', 'String')],
        );
        final root = _node(
          r'$Root',
          concreteLeaf: false,
          directSubTypes: [l1, l2],
          allConcreteLeaves: [l1, l2],
          fields: [_fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        expect(code, contains('L1 _node => _node.tag'));
        expect(
          code,
          isNot(contains(RegExp(r'L2 _node => _node\.tag,?\s*_ => null'))),
          reason: 'a clean covered hierarchy must not inject a read fallback',
        );
      },
    );

    // The three child-loop mutants (ids 25/31/38) rewrite the redundant
    // direct-child check in `_hasUnsealedDispatch`. The recursive node loop
    // rescues a NON-leaf non-sealed child, so these are only observable when
    // the direct child is a leaf or a sealed node, where the correct check
    // says "not unsealed" but the mutant says "unsealed" and injects a read
    // fallback. Each fixture below is fully covered (the subtype-only field
    // `extra` is carried by every leaf) so the correct output has no
    // `_ => null` fallback; the mutant adds one.

    test('an intent concrete-leaf NON-sealed child does not unseal (id25)', () {
      // Mutant id25: `intent && !(!isConcreteLeaf) &&` treats a concrete-leaf
      // child as unsealed. Correct: a leaf is not an unsealed dispatch.
      final mid = _node(
        r'$Mid',
        archetype: ArchetypeKind.intent,
        sealedRoot: false,
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [mid],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('Mid _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'Mid _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent concrete-leaf non-sealed child must not unseal',
      );
    });

    test('an intent concrete-leaf SEALED child does not unseal (id31)', () {
      // Mutant id31: `intent && (isConcreteLeaf && isSealedRoot)` wrongly
      // unseals a sealed concrete-leaf child.
      final mid = _node(
        r'$Mid',
        archetype: ArchetypeKind.intent,
        sealedRoot: true,
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [mid],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('Mid _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'Mid _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent concrete-leaf sealed child must not unseal',
      );
    });

    test('an intent non-leaf SEALED intermediate does not unseal (id38)', () {
      // Mutant id38: `!isConcreteLeaf && !(!isSealedRoot)` wrongly unseals a
      // sealed non-leaf intermediate with no unsealed descendants.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final l2 = _node(
        r'$L2',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final mid = _node(
        r'$Mid',
        concreteLeaf: false,
        sealedRoot: true,
        archetype: ArchetypeKind.intent,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [mid],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.extra'));
      expect(
        code,
        isNot(contains(RegExp(r'L2 _node => _node\.extra,?\s*_ => null'))),
        reason: 'an intent non-leaf sealed intermediate must not unseal',
      );
    });

    test('a subtype-only field not covering every leaf keeps its read fallback (L518)', () {
      // Mutant id6 flips `_coversEveryLeaf`'s `&&` to `||`. For a subtype-only
      // field carried by SOME but not all non-generic leaves, the correct
      // `_coversEveryLeaf` is false, so the subtype read keeps its `_ => null`
      // fallback; the mutant returns true and drops the fallback, emitting a
      // non-exhaustive read. `L2` does not carry `extra`, so coverage is false.
      final l1 = _node(
        r'$L1',
        fields: [_fld('id', 'String'), _fld('extra', 'String')],
      );
      final l2 = _node(r'$L2', fields: [_fld('id', 'String')]);
      final root = _node(
        r'$Root',
        concreteLeaf: false,
        directSubTypes: [l1, l2],
        allConcreteLeaves: [l1, l2],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('L1 _node => _node.extra'));
      expect(
        code,
        contains(RegExp(r'L1 _node => _node\.extra,?\s*_ => null')),
        reason: 'a subtype-only field not covering every leaf must keep the fallback',
      );
    });
  });
}
