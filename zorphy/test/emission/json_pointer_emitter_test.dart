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
  ArchetypeKind? archetypeKind,
  bool? sealedRoot,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: '$lib#$className',
  cleanName: concreteTypeName(className),
  archetype: archetypeKind ?? ArchetypeKind.entity,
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

  group('#1599 — JSON pointer boundary: RFC 6901 escaping, empty segments, array indices', () {
    test('a field wireName with ~ and / is emitted RFC 6901-escaped in its pointer', () {
      // RFC 6901: ~ -> ~0 and / -> ~1, with ~ escaped FIRST so the ~ in the
      // inserted ~1 is never re-escaped into ~01.
      final root = _node(
        r'$R',
        fields: [
          ZorphyFieldIr(name: 'alpha', type: 'String', wireName: 'a~b/c'),
          ZorphyFieldIr(name: 'plain', type: 'String'),
        ],
      );
      final ir = _ir([root]);
      final ep = JsonPointerEmitter(ir);
      // Render the resolvePath methods AND the pointer constants: the escaping
      // lives in the constant value, which a methods-only render omits.
      final constFields = <Field>[
        for (final cols in ep.pointerConstFields().values) ...cols,
      ];
      final code = ZorphyEmitter().emitSpecs([
        Class((c) {
          c.name = '_Probe';
          c.methods.addAll(ep.resolvePathMethods().values);
          c.fields.addAll(constFields);
        }),
      ]);
      expect(
        code,
        contains('/a~0b~1c'),
        reason:
            'wireName "a~b/c" must emit the RFC 6901 escaped pointer /a~0b~1c',
      );
      expect(code, contains('/plain'));
    });

    test(
      'a pointer with an empty segment falls through to the null default',
      () {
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
        // The default arm makes unknown / empty-segment pointers answer null
        // rather than a wrong lens, and there is no arm keyed to an empty segment.
        expect(code, contains('_ => null'));
        expect(code, isNot(contains('"" =>')));
      },
    );

    test(
      'a collection field is a whole-field pointer; index paths are not arms',
      () {
        final root = _node(
          r'$Bag',
          fields: [_fld('items', 'List<String>'), _fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        // The list resolves as a whole (/items), not by index: there is no
        // /items/0 or /items/- arm, so an index path falls to the null default.
        expect(code, contains('root.items')); // the list is a whole-field leaf
        expect(
          code,
          isNot(contains("indexOf('/', 1)")),
          reason:
              'a collection is not descended/indexed: /items/0 and /items/- '
              'are not arms and fall through to the null default',
        );
        expect(code, contains('_ => null'));
      },
    );

    test(
      'a negative array index is not an arm; it falls to the null default',
      () {
        final root = _node(
          r'$Bag',
          fields: [_fld('items', 'List<String>'), _fld('id', 'String')],
        );
        final code = _render(_ir([root]));
        // /items/- (and any /items/<index>) must not be an arm: the list is a
        // whole-field pointer, so a negative or numeric index path is not
        // dispatched and falls through to the null default.
        expect(code, isNot(contains('/items/-')));
        expect(code, isNot(contains("'/items/0'")));
        expect(code, contains('root.items')); // the whole-field leaf get
        expect(code, contains('_ => null'));
      },
    );

    // #1599 mutation-survivor killers. Each test pins an emitted shape that a
    // specific undetected mutant would change, so a re-sweep with the cheap
    // paired rung goes green instead of reporting Quality C.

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
      final ownerConsts = ep.pointerConstNames()['test.dart#' r'$R']!;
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
        archetypeKind: ArchetypeKind.intent,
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
        archetypeKind: ArchetypeKind.intent,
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
        archetypeKind: ArchetypeKind.intent,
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
        archetypeKind: ArchetypeKind.intent,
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
}
