// Paired test for
// zorphy/lib/src/emission/polymorphic_class_emitter/class_spec_keys.dart:
// the identity surface a hierarchy declares — the `principalKey` getter, the
// composite key typedef, and the type `ZorphyEntityBase<Id>` is parameterized
// with.
//
// Each case pins the branch a mutation of this file would flip: the scalar
// short-circuit, the ancestor-to-leaf type-parameter substitution in the
// `extends` clause's field union, the key component lookup that walks a field
// list (not just its first entry), and the computed-getter key whose declared
// return type is the identity's own type.

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

ZorphyNodeIr _node({
  String name = r'$Order',
  List<String> principalKeyFields = const ['id'],
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> directSubTypes = const [],
  List<String> typeParameters = const [],
  List<ZorphyUserMemberIr> computedGetters = const [],
  bool isSealedRoot = true,
}) => ZorphyNodeIr(
  className: name,
  qualifiedName: 'package:fixture/fixture.dart#$name',
  cleanName: concreteTypeName(name),
  archetype: ArchetypeKind.entity,
  isSealedRoot: isSealedRoot,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: superTypes,
  directSubTypes: directSubTypes,
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: concreteTypeName(name).toLowerCase(),
  principalKeyFields: principalKeyFields,
  fields: fields,
  typeParameters: typeParameters,
  computedGetters: computedGetters,
);

ZorphyUserMemberIr _getter(String name, {String? returnType}) =>
    ZorphyUserMemberIr(
      name: name,
      isFactory: false,
      returnType: returnType,
      typeParameters: const [],
      parameters: const [],
      bodySource: 'x',
      bodyIsLambda: true,
    );

String _emitNode(ZorphyNodeIr node, List<PolymorphicField> fields) =>
    const PolymorphicClassEmitter().emitNode(node: node, fields: fields);

void main() {
  group('principalKey getter', () {
    test('a SCALAR identity answers its own field, not a one-component record '
        'literal', () {
      final code = _emitNode(
        _node(
          fields: const [ZorphyFieldIr(name: 'id', type: 'String')],
        ),
        const [PolymorphicField(name: 'id', type: 'String')],
      );

      expect(code, contains('String get principalKey => id;'));
      // `(id: id)` would be a record, so the getter's declared type (the
      // identity field's own type) and its body would disagree.
      expect(code, isNot(contains('(id: id)')));
    });

    test('a COMPOSITE identity is the component MAP the store keys by '
        '(not a record literal)', () {
      final code = _emitNode(
        _node(
          principalKeyFields: const ['sellerId', 'sku'],
          fields: const [
            ZorphyFieldIr(name: 'sellerId', type: 'String'),
            ZorphyFieldIr(name: 'sku', type: 'String', isNullable: true),
          ],
        ),
        const [
          PolymorphicField(name: 'sellerId', type: 'String'),
          PolymorphicField(name: 'sku', type: 'String', isNullable: true),
        ],
      );

      // One declared key TYPE (the predicate key), spelling each component's
      // nullability — kept for the typed-predicate path (issue #1392).
      expect(
        code,
        contains('typedef OrderKey = ({String sellerId, String? sku});'),
      );
      // The getter yields the ordered COMPONENT MAP — the form
      // `ZfaStore.read`/`delete` address rows by (issue #1392). A record
      // literal would be rejected with `key.unsupported`. Whitespace-insensitive
      // because dart_style may wrap the long map literal.
      final flat = code.replaceAll(RegExp(r'\s+'), ' ');
      expect(flat, contains('Map<String, Object?> get principalKey'));
      expect(flat, contains('<String, Object?>{'));
      expect(flat, contains("'sellerId': sellerId"));
      expect(flat, contains("'sku': sku"));
      // The getter is NOT the record literal (the #843 shape, the #1392 bug).
      expect(flat, isNot(contains('get principalKey => (sellerId: sellerId')));
      // The identity is still ONE value for the base: the entity base takes the
      // record typedef (the marker is pure; the KeyField predicates are the
      // typed path).
      expect(code, contains('implements ZorphyEntityBase<OrderKey>'));
    });
  });

  group('the identity type', () {
    test('a key component is found wherever it sits in the field list', () {
      final code = _emitNode(
        _node(
          principalKeyFields: const ['name'],
          fields: const [
            ZorphyFieldIr(name: 'id', type: 'String'),
            ZorphyFieldIr(name: 'name', type: 'int'),
          ],
        ),
        const [
          PolymorphicField(name: 'id', type: 'String'),
          PolymorphicField(name: 'name', type: 'int'),
        ],
      );

      // The SECOND field is the key: a lookup that answers the first field
      // would parameterize the base with `String`.
      expect(code, contains('implements ZorphyEntityBase<int>'));
      expect(code, contains('int get principalKey => name;'));
    });

    test('a COMPUTED getter contributes its declared return type', () {
      final code = _emitNode(
        _node(computedGetters: [_getter('id', returnType: 'int')]),
        const [],
      );

      expect(code, contains('implements ZorphyEntityBase<int>'));
      expect(code, contains('int get principalKey => id;'));
    });

    test('a COMPUTED getter with no declared type falls back to String', () {
      // An inferred getter type carries no source text, so the canonical
      // identity type is the honest default rather than a guess.
      final code = _emitNode(_node(computedGetters: [_getter('id')]), const []);

      expect(code, contains('String get principalKey => id;'));
    });
  });

  group('inherited fields of a generic hierarchy', () {
    test('an ancestor field is redeclared in the CHILD\'s type parameters', () {
      // `Root<T>` declares `T value`; `Child<U>` implements it, so the leaf
      // must redeclare the field as `U value` — `T` is not in scope there.
      final ancestor = _node(name: r'$Root', typeParameters: const ['T']);
      final child = _node(
        name: r'$Child',
        typeParameters: const ['U'],
        isSealedRoot: false,
        superTypes: [ancestor],
      );
      final root = _node(
        name: r'$Root',
        typeParameters: const ['T'],
        directSubTypes: [child],
        fields: const [ZorphyFieldIr(name: 'value', type: 'T')],
      );

      final code = const PolymorphicClassEmitter().emit(
        root: root,
        fields: {
          r'$Root': const [PolymorphicField(name: 'value', type: 'T')],
          r'$Child': const [PolymorphicField(name: 'id', type: 'String')],
        },
        includeSentinelDeclarations: false,
      );

      // The `extends` clause binds the parent's parameter with the child's…
      expect(code, contains('final class Child<U> extends Root<U>'));
      // …and the redeclared field uses that same binding.
      expect(code, contains('@override\n  final U value;'));
      expect(code, isNot(contains('final T value;\n\n  final String id;')));
      // The carrier pair names the leaf's own parameter too.
      expect(code, contains('Child<U> call({U? value, String? id});'));
    });
  });
}
