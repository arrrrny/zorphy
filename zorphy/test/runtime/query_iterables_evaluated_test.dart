import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  final value = ZorphyDescriptorField<int, int>('value', (item) => item);

  test('filter returns the original iterable when no filter is supplied', () {
    final items = [1, 2, 3];

    final result = items.filter(null);

    expect(identical(result, items), isTrue);
    expect(result, [1, 2, 3]);
  });

  test('filter evaluates the supplied predicate', () {
    final items = [1, 2, 3, 2];

    expect(items.filter(value.eq(2)), [2, 2]);
    expect(items.filter(value.neq(2)), [1, 3]);
  });

  test('orderBy returns a copied list when no sort is supplied', () {
    final items = [3, 1, 2];

    final result = items.orderBy(null);
    items.add(0);

    expect(identical(result, items), isFalse);
    expect(result, [3, 1, 2]);
  });

  test('orderBy sorts ascending without mutating the source', () {
    final items = [3, 1, 2];
    final sortValue = ZorphyDescriptorField<int, Object?>(
      'value',
      (item) => item,
    );

    final result = items.orderBy(Sort<int>.asc(sortValue));

    expect(result, [1, 2, 3]);
    expect(items, [3, 1, 2]);
    expect(identical(result, items), isFalse);
  });

  test('orderBy sorts descending without mutating the source', () {
    final items = [3, 1, 2];
    final sortValue = ZorphyDescriptorField<int, Object?>(
      'value',
      (item) => item,
    );

    final result = items.orderBy(Sort<int>.desc(sortValue));

    expect(result, [3, 2, 1]);
    expect(items, [3, 1, 2]);
  });
}
