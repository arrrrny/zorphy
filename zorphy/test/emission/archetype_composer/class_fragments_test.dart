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
}
