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

  group('surviving mutants', () {
    // L86 (&&->|| in includeSentinelDeclarations), L94 (||/==/if in the
    // entity||state patch dispatch) and L95 (==state->!=state) are in
    // class_fragments.dart. An entity root must still get its patch surface and
    // a value root must not: the ||->&& and the ==/negation mutants change
    // whether the patches are emitted for those roots.
    ZorphyNodeIr _entity(String cn, List<ZorphyFieldIr> f, {ArchetypeKind archetype = ArchetypeKind.entity}) => ZorphyNodeIr(
      className: cn, qualifiedName: 'test.dart#$cn', cleanName: concreteTypeName(cn),
      archetype: archetype, isSealedRoot: true, isAbstractIntermediate: false,
      isConcreteLeaf: true, superTypes: const [], directSubTypes: const [],
      allConcreteLeaves: const [], discriminatorKey: 'kind',
      discriminatorValue: cn.toLowerCase(), principalKeyFields: const [], fields: f,
    );

    test('an entity root still emits its patch surface (L94 or/eq/if)', () {
      final out = const ArchetypeComposer().compose(
        _ir([_entity(r'$E', [_fld('id', 'String')])]),
      );
      // correct: entity||state is true -> _emitEntityPatches runs -> 'Patch<' present.
      // the ||->&&, ==->!= and negation mutants suppress it for an entity root.
      expect(out, contains('Patch<'));
    });

    test('a state root still emits its patch surface (L94 or/if, L95 eq)', () {
      final out = const ArchetypeComposer().compose(
        _ir([_entity(r'$S', [_fld('id', 'String')], archetype: ArchetypeKind.state)]),
      );
      // correct: entity||state is true (state) -> _emitEntityPatches runs -> 'Patch<'.
      // the ==state->!= mutant (L95) and the ||->&& / negation (L94 or/if)
      // suppress it for a state root.
      expect(out, contains('Patch<'));
    });
  });
}
