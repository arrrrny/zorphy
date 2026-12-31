import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class FieldItem {
  final int quantity;

  const FieldItem(this.quantity);
}

void main() {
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
