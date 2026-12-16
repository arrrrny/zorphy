// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_value_members.dart:
// the copyWith carrier's argument expressions.
//
// The carrier widens every parameter to `Object?`, then rebuilds through a
// `x == null ? _value.x : …` expression. That check PROMOTES `x` to non-null,
// so a cast to the non-nullable top type `Object` cannot narrow there and is
// omitted (arrrrny/zorphy#1160) — while a cast to any other declared type
// still narrows and stays.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({List<ZorphyFieldIr> fields = const []}) => ZorphyNodeIr(
  className: r'$Widget',
  qualifiedName: r'package:fixture/fixture.dart#$Widget',
  cleanName: concreteTypeName(r'$Widget'),
  archetype: ArchetypeKind.entity,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'widget',
  principalKeyFields: const ['id'],
  fields: fields,
  typeParameters: const [],
  computedGetters: const [],
);

String _emit(List<PolymorphicField> fields) =>
    const PolymorphicClassEmitter().emit(
      root: _node(),
      fields: {r'$Widget': fields},
      includeSentinelDeclarations: false,
    );

void main() {
  group('copyWith carrier casts', () {
    test('a non-nullable Object field is not cast to Object', () {
      // The `== null` check promoted `payload` to `Object`: the cast cannot
      // narrow, and `dart analyze --fatal-infos` reports it as
      // `unnecessary_cast` (#1160).
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'payload', type: 'Object'),
      ]);

      expect(
        code,
        contains('payload: payload == null ? _value.payload : payload'),
      );
      expect(code, isNot(contains('payload as Object')));
    });

    test('a non-nullable typed field still casts to its declared type', () {
      // Skipping the cast is only correct for the top type: `Object?` to
      // `String` genuinely narrows.
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'label', type: 'String'),
      ]);

      expect(
        code,
        contains('label: label == null ? _value.label : label as String'),
      );
    });

    test('a nullable Object? field keeps the sentinel form and no cast', () {
      // `_zorphyCopyWithIdentical` does not promote, but the target is the
      // top type `Object?`, which no cast can narrow either (#1152).
      final code = _emit(const [
        PolymorphicField(name: 'id', type: 'String'),
        PolymorphicField(name: 'note', type: 'Object', isNullable: true),
      ]);

      expect(code, contains('note: _zorphyCopyWithIdentical(note, _sentinel)'));
      expect(code, isNot(contains('note as Object?')));
    });
  });
}
