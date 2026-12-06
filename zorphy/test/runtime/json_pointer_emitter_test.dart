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
  principalKey: principalKey,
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
        final consts = emitter.pointerConstFields()[r'$Product']!;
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
        expect(emitter.resolvePathMethods(), isNot(contains(r'$Weird')));
        // But the pointer constants are kept, one per field.
        final consts = emitter.pointerConstFields()[r'$Weird']!;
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

        final consts = emitter.pointerConstFields()[r'$Collide']!;
        expect(consts.map((f) => f.name), contains('_idPointer'));
        expect(consts.map((f) => f.name), contains('idPointerPointer'));
        // The resolver's `id` arm uses the allocated `_idPointer`, and the
        // `idPointer` field's arm uses `idPointerPointer` — never a bare
        // `idPointer` arm that would collide with the payload member.
        final code = _render(ir);
        expect(code, contains('_idPointer => ZorphyLens<Collide, Object?>('));
        expect(code, contains('idPointerPointer => ZorphyLens<Collide'));
      },
    );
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
  });
}
