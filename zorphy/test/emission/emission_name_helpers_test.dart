// Paired test for lib/src/emission/emission_name_helpers.dart: the
// nodeMapKey / concreteTypeName / pascalCase / allocatePointerConstNames
// helpers every emitter and the composer share. nodeMapKey is the #1447
// qualifiedName keying (className fallback for hand-built IR); the pointer
// allocator is the #803 collision-free const naming.
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:test/test.dart';

/// A minimal hand-built node with an empty `qualifiedName` exercises the
/// className fallback of [nodeMapKey] (a hand-built IR the resolver never
/// produced).
ZorphyNodeIr _handNode(String className, {String qualifiedName = ''}) =>
    ZorphyNodeIr(
      className: className,
      qualifiedName: qualifiedName,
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
      fields: const [],
      intentName: null,
      replaySafe: null,
    );

void main() {
  group('nodeMapKey', () {
    test('keys a resolved node by its qualifiedName', () {
      final node = _handNode('Item', qualifiedName: 'lib.dart#Item');
      expect(nodeMapKey(node), 'lib.dart#Item');
    });

    test('falls back to className when qualifiedName is empty', () {
      final node = _handNode('Item', qualifiedName: '');
      expect(nodeMapKey(node), 'Item');
    });
  });

  group('concreteTypeName', () {
    test('strips the synthesized dollar prefix', () {
      expect(concreteTypeName(r'$Item'), 'Item');
      expect(concreteTypeName('Item'), 'Item');
    });
  });

  group('pascalCase', () {
    test('upper-cases the first character', () {
      expect(pascalCase('item'), 'Item');
      expect(pascalCase('Item'), 'Item');
    });

    test('leaves an empty name empty', () {
      expect(pascalCase(''), '');
    });
  });

  group('allocatePointerConstNames', () {
    test('names <field>Pointer when free', () {
      expect(
        allocatePointerConstNames(['id'], ['id'], 'Foo'),
        {'id': 'idPointer'},
      );
    });

    test('prefixes _ when the name collides with a member or the class', () {
      // A field whose candidate collides with a member gets the _ prefix (#803).
      expect(
        allocatePointerConstNames(['idPointer'], ['id'], 'Foo'),
        {'id': '_idPointer'},
      );
      // A candidate equal to the class name collides with the class in `taken`.
      expect(
        allocatePointerConstNames(const [], ['Foo'], 'FooPointer'),
        {'Foo': '_FooPointer'},
      );
    });

    test('keeps allocations distinct and deterministic in field order', () {
      final result = allocatePointerConstNames(['other'], ['a', 'b'], 'C');
      expect(result['a'], 'aPointer');
      expect(result['b'], 'bPointer');
      expect(result['a'], isNot(result['b']));
    });
  });
}