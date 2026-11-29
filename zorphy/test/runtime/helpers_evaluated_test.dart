// Evaluated behavioral tests for the pure helpers in lib/src/helpers.dart
// and lib/src/ast/type_ref.dart (issue #415 — raise the runtime mutation
// sweep toward 100% by asserting the helpers' real behavior, not shape).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/ast/type_ref.dart';
import 'package:zorphy/src/common/classes.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/helpers.dart';

void main() {
  group('helpers.replaceDollarTypesWithConcrete (evaluated, #415)', () {
    test(r'strips $ from a plain interface type', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA'), 'DraftA');
    });

    test(r'strips $ recursively inside generics', () {
      expect(
        replaceDollarTypesWithConcrete(r'Map<String, $Child>'),
        'Map<String, Child>',
      );
      expect(
        replaceDollarTypesWithConcrete(r'List<List<$Item>>'),
        'List<List<Item>>',
      );
    });

    test('preserves outer nullability (mutant: drops ? -> killed)', () {
      expect(replaceDollarTypesWithConcrete(r'$DraftA?'), 'DraftA?');
      expect(replaceDollarTypesWithConcrete('String?'), 'String?');
    });

    test('leaves concrete types untouched', () {
      expect(replaceDollarTypesWithConcrete('String'), 'String');
      expect(replaceDollarTypesWithConcrete('int'), 'int');
    });
  });

  group('helpers.getDistinctFields (evaluated, #415)', () {
    Interface ifaceWith(String name, String type) => Interface(
          'I',
          const [],
          const [],
          [NameType(name, type)],
        );

    test('class field matching an interface field keeps the class field', () {
      final result = getDistinctFields([
        NameTypeClassComment('x', 'String', 'C'),
        NameTypeClassComment('y', 'bool', 'C'),
      ], [ifaceWith('x', 'int')]);
      expect(result.map((f) => f.name), ['x', 'y']);
      // The class's own field wins (firstOrNullWhere over allFields).
      expect(result.first.type, 'String');
      expect(result.first.className, 'C');
    });

    test('interface-only field is synthesized with the interface name', () {
      final result = getDistinctFields([
        NameTypeClassComment('b', 'int', 'C'),
      ], [ifaceWith('a', 'String')]);
      expect(result.map((f) => f.name), ['a', 'b']);
      expect(result.first.type, 'String');
      expect(result.first.className, 'I');
    });

    test('duplicate class fields collapse to one', () {
      final result = getDistinctFields([
        NameTypeClassComment('x', 'String', 'C'),
        NameTypeClassComment('x', 'String', 'C'),
      ], const []);
      expect(result.length, 1);
    });

    test('field shared by two interfaces is added once', () {
      final result = getDistinctFields(
        const [],
        [ifaceWith('x', 'String'), ifaceWith('x', 'int')],
      );
      expect(result.length, 1);
      expect(result.single.type, 'String');
    });
  });

  group('type_ref.referType (evaluated, #415)', () {
    test('nullable scalar keeps the ? verbatim (code_builder workaround)', () {
      final ref = referType('String?');
      expect(ref.symbol, 'String?');
      expect(ref.types, isEmpty);
    });

    test('generic type splits args and keeps base symbol', () {
      final ref = referType('Map<String, int>');
      expect(ref.symbol, 'Map');
      expect(ref.types.map((t) => t.symbol), ['String', 'int']);
    });

    test('nullable generic keeps the full string verbatim (workaround)', () {
      final ref = referType('List<int>?');
      expect(ref.symbol, 'List<int>?');
      expect(ref.types, isEmpty);
    });

    test('nested generic args recurse (mutant: flat -> killed)', () {
      final ref = referType('Map<String, List<int>>');
      expect(ref.symbol, 'Map');
      final inner = ref.types.last as TypeReference;
      expect(inner.symbol, 'List');
      expect((inner.types.single as TypeReference).symbol, 'int');
    });

    test('withLibrary copies symbol/types and sets url', () {
      final ref = withLibrary(referType('Map<String, int>'), 'package:x/x.dart');
      expect(ref.url, 'package:x/x.dart');
      expect(ref.symbol, 'Map');
      expect(ref.types.length, 2);
    });

    test(r'referConcreteType strips all $ (mutant: keeps -> killed)', () {
      expect(referConcreteType(r'$$Base').symbol, 'Base');
    });

    test('TypeReference round-trips through DartEmitter as text', () {
      final lib = Library((b) => b.body.add(
            Field((f) => f
              ..name = 'x'
              ..type = referType('Map<String, int>?')
              ..modifier = FieldModifier.final$),
          ));
      final out = lib.accept(DartEmitter()).toString();
      expect(out, contains('final Map<String, int>? x'));
    });
  });
}
