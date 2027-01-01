// Mutation kill set for `zorphy_annotation/lib/src/query/field.dart` (specs/440 row 54 / gap10).
//
// Exercises every `ZorphyDescriptorField` constructor arity and reads back each
// field so the accessors and the positional optional parameters are all
// observed at runtime, and verifies coexistence with `code_builder.Field`
// without `hide Field` (#1746).

import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('ZorphyDescriptorField', () {
    test('name-only construction exposes the name and null accessors', () {
      const field = ZorphyDescriptorField<int, int>('age');
      expect(field.name, 'age');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });

    test('a read accessor is carried and extracts the value', () {
      final field = ZorphyDescriptorField<int, int>('age', (row) => row);
      expect(field.name, 'age');
      expect(field.getValue, isNotNull);
      expect(field.getValue!(7), 7);
      expect(field.setValue, isNull);
    });

    test('a write accessor is carried and rebuilds the entity', () {
      final field = ZorphyDescriptorField<int, String>(
        'label',
        null,
        (row, value) => value as int,
      );
      expect(field.getValue, isNull);
      expect(field.setValue, isNotNull);
      expect(field.setValue!(5, 9), 9);
    });

    test('both accessors are carried together', () {
      final field = ZorphyDescriptorField<int, int>(
        'n',
        (row) => row + 1,
        (row, v) => v as int,
      );
      expect(field.getValue!(1), 2);
      expect(field.setValue!(0, 9), 9);
    });

    test(
      'two fields with the same name but different accessors are distinct',
      () {
        const a = ZorphyDescriptorField<int, int>('x');
        final b = ZorphyDescriptorField<int, int>('x', (row) => row);
        expect(a.name, b.name);
        expect(a.getValue, isNull);
        expect(b.getValue, isNotNull);
      },
    );

    test('coexists unqualified with code_builder.Field (#1746)', () {
      final spec = Field(
        (b) => b
          ..name = 'id'
          ..type = refer('String'),
      );
      const descriptor = ZorphyDescriptorField<int, String>('id');
      expect(spec.name, descriptor.name);
    });
  });
}
