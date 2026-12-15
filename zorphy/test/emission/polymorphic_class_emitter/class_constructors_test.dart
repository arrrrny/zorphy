// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_constructors.dart:
// the snapshotting `fromTrusted` seam and its const-ness rule.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _leaf(String className, {List<ZorphyFieldIr> fields = const []}) =>
    ZorphyNodeIr(
      className: className,
      cleanName: concreteTypeName(className),
      archetype: ArchetypeKind.entity,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'kind',
      discriminatorValue: concreteTypeName(className).toLowerCase(),
      principalKeyFields: const ['id'],
      fields: fields,
    );

String _emit(List<PolymorphicField> fields) => const PolymorphicClassEmitter()
    .emitNode(node: _leaf(r'$Order'), fields: fields);

void main() {
  test('fromTrusted snapshots a collection and is therefore not const', () {
    final code = _emit(const [
      PolymorphicField(name: 'id', type: 'String'),
      PolymorphicField(name: 'tags', type: 'List<String>'),
    ]);

    // The parameter is the caller's collection; the initializer takes the
    // unmodifiable copy, so a later mutation of the caller's list cannot
    // change the built instance (#1040, aligned across archetypes by #1137).
    expect(
      code,
      contains(
        'Order.fromTrusted({required this.id, required List<String> tags})',
      ),
    );
    expect(code, contains('tags = List<String>.unmodifiable(tags)'));
    // A constructor with an initializer list cannot be const.
    expect(code, isNot(contains('const Order.fromTrusted')));
  });

  test('a scalar-only fromTrusted stays const', () {
    final code = _emit(const [PolymorphicField(name: 'id', type: 'String')]);

    expect(code, contains('const Order.fromTrusted({required this.id})'));
  });

  test(
    'a nullable collection is null-guarded, an explicit null stays null',
    () {
      final code = _emit(const [
        PolymorphicField(name: 'tags', type: 'List<String>', isNullable: true),
      ]);

      expect(
        code,
        contains(
          'tags = tags == null ? null : List<String>.unmodifiable(tags)',
        ),
      );
      // A nullable field is optional: `required this.tags` would reject the
      // null the field exists to allow.
      expect(code, isNot(contains('required this.tags')));
    },
  );
}
