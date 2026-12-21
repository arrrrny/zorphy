// Paired test for
// zorphy/lib/src/emission/archetype_composer/compose_tail.dart: the codec
// helper selection for intents and the intent fixture fragments.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyFieldIr _fld(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _intent(List<ZorphyFieldIr> fields) => ZorphyNodeIr(
  className: r'$SkuIntent',
  qualifiedName: 'test.dart#\$SkuIntent',
  cleanName: concreteTypeName(r'$SkuIntent'),
  archetype: ArchetypeKind.intent,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'sku_intent',
  principalKeyFields: const [],
  fields: fields,
  intentName: 'sku_intent',
  replaySafe: true,
);

PolymorphicIr _ir(List<ZorphyNodeIr> nodes) => PolymorphicIr(
  nodes: {for (final n in nodes) n.qualifiedName: n},
  roots: nodes,
  diagnostics: const [],
);

void main() {
  test("an intent's num field selects the non-widening decode helper", () {
    // Intent decoders disable numeric widening (#232): `num` must decode as
    // `_boundaryAs<num>`, never `_boundaryDouble`, or a caller's `num` value
    // would be narrowed and rejected (review on #242).
    final out = const ArchetypeComposer().compose(
      _ir([
        _intent([_fld('price', 'num')]),
      ]),
    );

    expect(out, contains('_boundaryAs<num>(raw_price'));
    expect(out, isNot(contains('_boundaryDouble(')));
  });

  test('an intent root receives its mock and wire fixture fragments', () {
    final out = const ArchetypeComposer().compose(
      _ir([
        _intent([_fld('sku', 'String')]),
      ]),
    );

    expect(out, contains('class SkuIntentMockData'));
    expect(out, contains('class SkuIntentWireFixtures'));
  });

  test('an intent forwards a foreign mock contract to its seeder', () {
    // arrrrny/zorphy#1262: the intent tail is the SECOND emit site, and it
    // must receive the foreign contracts the builder discovered.
    final out = const ArchetypeComposer().compose(
      _ir([
        _intent([_fld('balance', 'ZfaMoney')]),
      ]),
      foreignMockContracts: {'ZfaMoney'},
    );

    expect(out, contains('ZfaMoneyMockData.single('));
  });

  test('without the foreign contract the intent mock keeps the fallback', () {
    final out = const ArchetypeComposer().compose(
      _ir([
        _intent([_fld('balance', 'ZfaMoney')]),
      ]),
    );

    expect(out, contains('has no seedable value'));
    expect(out, isNot(contains('ZfaMoneyMockData')));
  });
}
