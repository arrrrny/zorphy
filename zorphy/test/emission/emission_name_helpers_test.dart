// Paired test for lib/src/emission/emission_name_helpers.dart: the
// nodeMapKey / concreteTypeName / pascalCase / allocatePointerConstNames
// helpers every emitter and the composer share. nodeMapKey is the #1447
// qualifiedName keying (className fallback for hand-built IR); the pointer
// allocator is the #803 collision-free const naming.
import 'package:code_builder/code_builder.dart';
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

/// Emits [expression] to its source text with a scoped [DartEmitter] — the
/// helper returns a code_builder [Expression], so the pair asserts the emitted
/// literal text, not an inline stub (#1692 cycle 4: the direct emission is
/// reachable via `expression.accept(DartEmitter.scoped(...))`).
String _source(Expression expression) => expression
    .accept(
      DartEmitter.scoped(orderDirectives: true, useNullSafetySyntax: true),
    )
    .toString();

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

  group('escapedStringLiteral', () {
    // The helper added by f4acf130 (#534/#1518): it pre-escapes `\` and `$`
    // so a `$`-bearing name never interpolates in the emitted literal, and
    // leaves ordinary names byte-identical. These are the helper's own pair
    // assertions — the emitter pairs (towire_body/fromwire_body/sections_a)
    // cover it transitively, this pair pins the helper directly (#1713).
    test('escapes a dollar-bearing name into an escaped literal', () {
      expect(_source(escapedStringLiteral(r'$price')), r"'\$price'");
    });

    test('escapes a dollar in the middle of a name', () {
      expect(_source(escapedStringLiteral(r'a$b')), r"'a\$b'");
    });

    test('escapes a backslash in the emitted literal', () {
      expect(_source(escapedStringLiteral(r'a\b')), r"'a\\b'");
    });

    test('escapes dollar and backslash together', () {
      expect(_source(escapedStringLiteral(r'a$b\c')), r"'a\$b\\c'");
    });

    test('leaves an ordinary name byte-identical (negative control)', () {
      expect(_source(escapedStringLiteral('Greeting')), r"'Greeting'");
    });

    test('emits an empty string as an empty literal', () {
      expect(_source(escapedStringLiteral('')), "''");
    });
  });

  group('allocatePointerConstNames', () {
    test('names <field>Pointer when free', () {
      expect(allocatePointerConstNames(['id'], ['id'], 'Foo'), {
        'id': 'idPointer',
      });
    });

    test('prefixes _ when the name collides with a member or the class', () {
      // A field whose candidate collides with a member gets the _ prefix (#803).
      expect(allocatePointerConstNames(['idPointer'], ['id'], 'Foo'), {
        'id': '_idPointer',
      });
      // A candidate equal to the class name collides with the class in `taken`.
      expect(allocatePointerConstNames(const [], ['Foo'], 'FooPointer'), {
        'Foo': '_FooPointer',
      });
    });

    test('keeps allocations distinct and deterministic in field order', () {
      final result = allocatePointerConstNames(['other'], ['a', 'b'], 'C');
      expect(result['a'], 'aPointer');
      expect(result['b'], 'bPointer');
      expect(result['a'], isNot(result['b']));
    });
  });
}
