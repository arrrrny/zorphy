// Paired test for
// zorphy/lib/src/emission/archetype_composer/node_helpers.dart: the contract
// sets the mock seeder receives, including the foreign contracts merged into
// the known ones (arrrrny/zorphy#1262) and the visibility filter that still
// wins over them.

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
  test('a foreign contract joins the known contracts', () {
    final out = const ArchetypeComposer().compose(
      _ir([
        _value(r'$Wallet', [_fld('balance', 'ZfaMoney')]),
      ]),
      foreignMockContracts: {'ZfaMoney'},
    );

    expect(out, contains('ZfaMoneyMockData.single('));
  });

  test('the visibility filter still excludes a hidden node', () {
    // `Hidden` is a node of this run, but its MockData is not nameable from
    // the emitting library: registering it would emit a reference that does
    // not compile, so the seeder keeps its unseedable fallback.
    final ir = _ir([
      _value(r'$Hidden', [_fld('id', 'String')]),
      _value(r'$Wallet', [_fld('hidden', 'Hidden')]),
    ]);

    final out = const ArchetypeComposer().compose(
      ir,
      visibleMockContracts: <String>{},
    );

    expect(out, isNot(contains('HiddenMockData.single(')));
  });

  test('a visible node is registered', () {
    final ir = _ir([
      _value(r'$Hidden', [_fld('id', 'String')]),
      _value(r'$Wallet', [_fld('hidden', 'Hidden')]),
    ]);

    final out = const ArchetypeComposer().compose(
      ir,
      visibleMockContracts: {'Hidden'},
    );

    expect(out, contains('HiddenMockData.single('));
  });
}
