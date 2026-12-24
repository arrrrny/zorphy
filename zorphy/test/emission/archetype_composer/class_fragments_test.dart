// Paired test for
// zorphy/lib/src/emission/archetype_composer/class_fragments.dart: the class,
// patch and mock fragments of a non-intent hierarchy, including the foreign
// mock contracts forwarded to the mock seeder (arrrrny/zorphy#1262).

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _value(String className, List<ZorphyFieldIr> fields) =>
    ZorphyNodeIr(
      className: className,
      qualifiedName: 'test.dart#$className',
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.value,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const [],
      fields: fields,
    );

ZorphyNodeIr _node(
  String className,
  ArchetypeKind archetype, {
  List<String> typeParameters = const [],
  List<ZorphyFieldIr>? fields,
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const ['id'],
  fields: fields ?? [_fld('id', 'String')],
  typeParameters: typeParameters,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

void main() {
  test('a value hierarchy seeds a foreign contract through its MockData', () {
    // The class-fragments emit site must hand the foreign contracts to the
    // mock seeder; without them the concrete foreign class is unseedable.
    final out = const ArchetypeComposer().compose(
      _ir([
        _value(r'$Wallet', [_fld('balance', 'ZfaMoney')]),
      ]),
      foreignMockContracts: {'ZfaMoney'},
    );

    expect(out, contains('ZfaMoneyMockData.single('));
  });

  test('without the foreign contract the mock keeps the fallback', () {
    final out = const ArchetypeComposer().compose(
      _ir([
        _value(r'$Wallet', [_fld('balance', 'ZfaMoney')]),
      ]),
    );

    expect(out, contains('has no seedable value'));
    expect(out, isNot(contains('ZfaMoneyMockData')));
  });

  test('a non-generic entity root emits its patch (L94 entity side)', () {
    // L93-95 guard: typeParameters empty && (entity || state). An entity root
    // must emit <Root>Patch; the &&/invert/!= mutants suppress or re-emit it.
    final out = const ArchetypeComposer().compose(
      _ir([_node(r'$Order', ArchetypeKind.entity)]),
    );
    expect(out, contains('OrderPatch'));
  });

  test('a non-generic state root emits its patch (L94 state side)', () {
    final out = const ArchetypeComposer().compose(
      _ir([_node(r'$State', ArchetypeKind.state)]),
    );
    expect(out, contains('StatePatch'));
  });

  test('a non-generic value root emits no patch (L94/L95 != mutants)', () {
    // value != entity and value != state are both false, so the inner guard is
    // false and no patch is emitted; the ==/!= mutants flip this.
    final out = const ArchetypeComposer().compose(
      _ir([
        _value(r'$Plain', [_fld('balance', 'String')]),
      ]),
    );
    expect(out, isNot(contains('PlainPatch')));
  });

  test('a generic entity root emits no root patch (L93 outer guard)', () {
    // typeParameters non-empty -> the outer guard is false, so no <Root>Patch;
    // the L95 void-call mutant would wrongly emit one.
    final out = const ArchetypeComposer().compose(
      _ir([
        _node(r'$Box', ArchetypeKind.entity, typeParameters: const ['T']),
      ]),
    );
    expect(out, isNot(contains('BoxPatch')));
  });

  test('a multi-root nullable hierarchy declares the sentinel once (L86 &&->||)', () {
    // needsSentinel is true (a dynamic leaf, #433), so the library-level
    // sentinel must be emitted on the first root only; the || mutant repeats it
    // on every root, duplicating the _ZorphyCopyWithSentinel declaration.
    final out = const ArchetypeComposer().compose(
      _ir([
        _node(
          r'$Order',
          ArchetypeKind.entity,
          fields: [_fld('id', 'String'), _fld('meta', 'dynamic')],
        ),
        _node(r'$Item', ArchetypeKind.entity),
      ]),
    );
    expect(
      RegExp(r'final class _ZorphyCopyWithSentinel\b').allMatches(out).length,
      1,
    );
  });

  test(
    'a multi-root entity hierarchy emits per-root pointer constants (L77/L101)',
    () {
      // Every non-generic root gets per-field pointer constants; the L77
      // extraFields append declares them on the class fragment and the L101
      // pointerConstNames arg makes the patch read them instead of
      // re-emitting the '/id' literal. A bare `contains('idPointer')` does
      // not discriminate: the lens, boundary and mock emitters name the
      // constant independently, so it still matches with either site
      // removed (review F2). Assert the L77 declaration and the L101 patch
      // reference separately.
      final out = const ArchetypeComposer().compose(
        _ir([
          _node(r'$Order', ArchetypeKind.entity),
          _node(r'$Item', ArchetypeKind.entity),
        ]),
      );
      // L77: the class fragment declares one const per field, per root.
      expect(
        RegExp(r"static const String idPointer = '/id';")
            .allMatches(out)
            .length,
        2,
      );
      // L101: each standalone patch's changedPaths reads its root's class
      // constant; the literal-only form means the pointerConstNames arg
      // never reached the emitter.
      expect(out, contains('pointer.isEmpty ? Order.idPointer :'));
      expect(out, contains('pointer.isEmpty ? Item.idPointer :'));
    },
  );
}
