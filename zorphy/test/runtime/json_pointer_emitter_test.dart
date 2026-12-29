// Unit tests for the IR-native JSON-Pointer emitter's write-lens rebuild
// (issue #230 / arrrrny/zorphy#541, review finding 1).
//
// A sealed root's `resolvePath` write lens dispatches the rebuild over the
// concrete leaves below the root. A GENERIC leaf is pruned from those arms (a
// static `copyWith` cannot name its type parameter) and the root emits `sealed`,
// so a switch over only the non-generic leaves is non-exhaustive and the
// generated code fails to compile (`non_exhaustive_switch_expression`). The
// rebuild must add a `_ => root` wildcard whenever such a leaf exists — and must
// NOT add one when every runtime subtype is already covered, or the wildcard is
// unreachable (`unreachable_switch_case` fails `--fatal-infos` CI).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/json_pointer_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.entity,
  bool concreteLeaf = true,
  List<String> typeParameters = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<ZorphyNodeIr> allConcreteLeaves = const [],
  List<ZorphyFieldIr> fields = const [],
  String? principalKey = 'id',
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: !concreteLeaf,
  isAbstractIntermediate: !concreteLeaf,
  isConcreteLeaf: concreteLeaf,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: allConcreteLeaves,
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: principalKey == null
      ? const []
      : List<String>.unmodifiable([principalKey]),
  fields: fields,
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

/// Renders every `resolvePath` the emitter produces, spliced into a probe class
/// so the static methods render as real class-body members.
String _render(PolymorphicIr ir) => ZorphyEmitter().emitSpecs([
  Class((c) {
    c.name = '_Probe';
    c.methods.addAll(JsonPointerEmitter(ir).resolvePathMethods().values);
  }),
]);

/// Composes the WHOLE generated library for [ir] through the real composer —
/// the surface the lens, the descriptor and the boundary codec all share.
String _compose(PolymorphicIr ir) => const ArchetypeComposer().compose(ir);

/// How many times [literal] occurs in [source] — the measure of the #802 dedup:
/// a field's pointer literal must exist exactly ONCE per field.
int _occurrences(String source, String literal) =>
    literal.allMatches(source).length;

void main() {
  group('JsonPointerEmitter pointer constants (arrrrny/zorphy#802)', () {
    test(
      'emits one <field>Pointer const per field and the resolver uses it',
      () {
        final leaf = _node(
          r'$Product',
          fields: [_fld('id', 'String'), _fld('price', 'double')],
        );
        final ir = _ir([leaf]);
        final emitter = JsonPointerEmitter(ir);

        // One `static const String <field>Pointer = '/<field>';` per field.
        final consts = emitter.pointerConstFields()[nodeMapKey(leaf)]!;
        expect(consts.map((f) => f.name), contains('idPointer'));
        expect(consts.map((f) => f.name), contains('pricePointer'));

        // The resolver references the constant, never a fresh '/id' literal.
        final code = _render(ir);
        expect(code, contains('idPointer => ZorphyLens<Product, Object?>('));
        expect(code, contains('path: idPointer,'));
        expect(code, contains('pricePointer => ZorphyLens<Product, Object?>('));
        // The pointer literal appears ONLY in the const declaration, not in the
        // switch arms (the dedup the issue asks for).
        expect(code, isNot(contains("'/id' =>")));
        expect(code, isNot(contains("path: '/id'")));
      },
    );

    test(
      'a node with a resolvePath field keeps its pointer constants (#803)',
      () {
        // The node declares an instance field named `resolvePath`, so the
        // static resolver method is skipped (it would clash) — but the lens
        // and descriptor still reference `<Entity>.<field>Pointer`, so the
        // constants MUST still be emitted or the generated code is undeclared.
        final leaf = _node(
          r'$Weird',
          fields: [_fld('id', 'String'), _fld('resolvePath', 'String')],
        );
        final ir = _ir([leaf]);
        final emitter = JsonPointerEmitter(ir);

        // The static resolver is still skipped for this node.
        expect(emitter.resolvePathMethods(), isNot(contains(nodeMapKey(leaf))));
        // But the pointer constants are kept, one per field.
        final consts = emitter.pointerConstFields()[nodeMapKey(leaf)]!;
        expect(consts.map((f) => f.name), contains('idPointer'));
        expect(consts.map((f) => f.name), contains('resolvePathPointer'));
      },
    );

    test(
      'a payload member named <x>Pointer forces a _-prefixed const (#803)',
      () {
        // Fields `id` and `idPointer`: the plain spelling for `id` would be
        // `idPointer`, which collides with the existing payload member, so it
        // moves to `_idPointer` — and the resolver references that same name.
        final leaf = _node(
          r'$Collide',
          fields: [_fld('id', 'String'), _fld('idPointer', 'String')],
        );
        final ir = _ir([leaf]);
        final emitter = JsonPointerEmitter(ir);

        final consts = emitter.pointerConstFields()[nodeMapKey(leaf)]!;
        expect(consts.map((f) => f.name), contains('_idPointer'));
        expect(consts.map((f) => f.name), contains('idPointerPointer'));
        // The resolver's `id` arm uses the allocated `_idPointer`, and the
        // `idPointer` field's arm uses `idPointerPointer` — never a bare
        // `idPointer` arm that would collide with the payload member.
        final code = _render(ir);
        expect(code, contains('_idPointer => ZorphyLens<Collide, Object?>('));
        expect(code, contains('idPointerPointer => ZorphyLens<Collide'));

        // The two CROSS-CLASS consumers — `<Name>Lenses.path` and
        // `<Name>Fields.pointer` — are emitted in sibling classes and read the
        // const by its `<Entity>.<name>` spelling, so they are the sites a
        // drifted allocation breaks first (review finding on #803). Compose the
        // entity and assert both reference the SAME `_`-prefixed name the
        // entity declares.
        final composed = _compose(ir);
        expect(
          composed,
          contains('static const String _idPointer = \'/id\';'),
          reason: 'the entity declares the collided const under the _ prefix',
        );
        expect(composed, contains('path: Collide._idPointer,'));
        expect(composed, contains('pointer: Collide._idPointer,'));
      },
    );

    test('a field named like the class minus Pointer is _-prefixed (#803)', () {
      // Class `FooPointer` with a field `Foo`: the plain spelling `FooPointer`
      // is the ENCLOSING CLASS's own name, and Dart rejects a member named
      // like its class — so the constant (and every reference) moves to
      // `_FooPointer`. Reserving the class name belongs in the allocation, not
      // in one emitter: a partial change would emit a reference to a name the
      // entity never declares.
      final leaf = _node(
        r'$FooPointer',
        fields: [_fld('id', 'String'), _fld('Foo', 'String')],
      );
      final composed = _compose(_ir([leaf]));

      expect(composed, contains("static const String _FooPointer = '/Foo';"));
      expect(
        composed,
        isNot(contains('static const String FooPointer')),
        reason: 'a member named like its enclosing class does not compile',
      );
      expect(composed, contains('path: FooPointer._FooPointer,'));
      expect(composed, contains('pointer: FooPointer._FooPointer,'));
    });

    test('a composed field owns exactly ONE pointer literal (#802, #803)', () {
      // The finding this pins: `fromWire` used to re-emit `'/id'`, so one
      // field carried two independent literals and two independent mutants.
      // The decode side now references the same `static const` the resolver,
      // lens and descriptor use, so the literal exists exactly once.
      final leaf = _node(
        r'$Product',
        fields: [_fld('id', 'String'), _fld('price', 'double')],
      );
      final composed = _compose(_ir([leaf]));

      expect(composed, contains('static const String idPointer = \'/id\';'));
      expect(_occurrences(composed, "'/id'"), 1);
      expect(_occurrences(composed, "'/price'"), 1);
      // The decode path references the declared constant, unqualified: the
      // codec members live on the same class as the const.
      expect(composed, contains('_boundaryAs<String>(raw_id, idPointer'));
      expect(composed, contains('_boundaryDouble(raw_price, pricePointer'));
    });
  });

  group('JsonPointerEmitter rebuild wildcard', () {
    test('a pruned generic leaf below the root adds a _ => root wildcard', () {
      // `Gen` is a generic leaf pruned from the switch arms, so the write lens
      // over the sealed root `Hub` is non-exhaustive without a wildcard.
      final inner = _node(r'$Inner', fields: [_fld('id', 'String')]);
      final generic = _node(
        r'$Gen',
        typeParameters: ['T'],
        fields: [_fld('id', 'String')],
      );
      final stage = _node(
        r'$Stage',
        concreteLeaf: false,
        directSubTypes: [inner, generic],
      );
      final root = _node(
        r'$Hub',
        concreteLeaf: false,
        directSubTypes: [stage],
        fields: [_fld('id', 'String')],
      );
      final code = _render(_ir([root]));
      expect(code, contains('switch (root) {'));
      expect(
        code,
        contains('Inner _node => _node.copyWith(id: value as String)'),
      );
      // The generic leaf takes no arm of its own ...
      expect(code, isNot(contains('Gen _node')));
      // ... but the pruned generic leaf is covered by the wildcard fallback.
      expect(code, contains('_ => root'));
    });

    test('a generic-free sealed root omits the wildcard arm', () {
      // Negative side: every runtime subtype below the root is a non-generic
      // concrete leaf, so the arms already cover them all and a `_ => root`
      // wildcard would be unreachable.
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
      expect(code, contains('switch (root) {'));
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

    test('a pruned generic leaf also adds the read/write fallbacks', () {
      // `id` is carried only by `Inner`, so the lens dispatches on the
      // subtype; the generic `Gen<T>` is a possible receiver with no arm, so
      // the switch expressions are non-exhaustive without the fallbacks.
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
  });
}
