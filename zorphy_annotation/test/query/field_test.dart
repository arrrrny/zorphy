// Paired test for zorphy_annotation/lib/src/query/field.dart (§3.9).
// Field is the type-safe query descriptor: a name plus optional read/write
// accessors. The null-when-unsupplied contract (getValue/setValue are null
// without a write bridge) and the pass-through accessors are the behavior.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

class _Entity {
  const _Entity(this.v);
  final int v;
}

final class FieldItem {
  final int quantity;

  const FieldItem(this.quantity);
}

void main() {
  group('Field', () {
    test('stores the name and exposes the read/write accessors', () {
      final field = Field<_Entity, int>(
        'age',
        (e) => e.v,
        (e, v) => _Entity(v as int),
      );
      expect(field.name, 'age');
      expect(field.getValue!(_Entity(7)), 7);
      expect(field.setValue!(_Entity(1), 42).v, 42);
    });

    test('getValue/setValue are null when not supplied', () {
      final field = Field<_Entity, int>('age');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });

    test('a read-only field (getValue only) leaves setValue null', () {
      final field = Field<_Entity, int>('age', (e) => e.v);
      expect(field.getValue!(_Entity(3)), 3);
      expect(field.setValue, isNull);
    });
  });

  group('ZorphyDescriptorField', () {
    test('aliases Field and preserves name and read/write accessors', () {
      final Field<FieldItem, int> field = ZorphyDescriptorField<FieldItem, int>(
        'quantity',
        (item) => item.quantity,
        (item, value) => FieldItem(value as int),
      );

      expect(field.name, 'quantity');
      expect(field.getValue!(const FieldItem(7)), 7);
      expect(field.setValue!(const FieldItem(1), 8).quantity, 8);
    });

    test('supports const descriptor-only fields', () {
      const ZorphyDescriptorField<FieldItem, int> field =
          ZorphyDescriptorField<FieldItem, int>('quantity');

      expect(field.name, 'quantity');
      expect(field.getValue, isNull);
      expect(field.setValue, isNull);
    });
  });
}
