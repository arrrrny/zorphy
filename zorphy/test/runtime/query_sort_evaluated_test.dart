import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  final value = Field<int, Object?>('value', (item) => item);

  test('constructors and field extensions preserve sort direction', () {
    expect(Sort(value).descending, isFalse);
    expect(Sort(value, descending: true).descending, isTrue);
    expect(Sort.asc(value).descending, isFalse);
    expect(Sort.desc(value).descending, isTrue);
    expect(value.asc().descending, isFalse);
    expect(value.desc().descending, isTrue);
    expect(value.asc().field, same(value));
    expect(value.desc().field, same(value));
  });

  test('toJson serializes the field name and direction', () {
    expect(value.asc().toJson(), {'field': 'value', 'descending': false});
    expect(value.desc().toJson(), {'field': 'value', 'descending': true});
  });

  test('equal values compare as zero in either direction', () {
    expect(value.asc().compare(1, 1), 0);
    expect(value.desc().compare(1, 1), 0);

    final nullable = Field<int?, Object?>('value', (item) => item);
    expect(nullable.asc().compare(null, null), 0);
    expect(nullable.desc().compare(null, null), 0);
  });

  test('comparable values honor ascending and descending order', () {
    expect(value.asc().compare(1, 2), isNegative);
    expect(value.asc().compare(2, 1), isPositive);
    expect(value.desc().compare(1, 2), isPositive);
    expect(value.desc().compare(2, 1), isNegative);
  });

  test('nulls sort first ascending and last descending', () {
    final nullable = Field<int?, Object?>('value', (item) => item);

    expect(nullable.asc().compare(null, 1), isNegative);
    expect(nullable.asc().compare(1, null), isPositive);
    expect(nullable.desc().compare(null, 1), isPositive);
    expect(nullable.desc().compare(1, null), isNegative);
  });

  test('non-comparable values compare as zero', () {
    final field = Field<Object, Object?>('value', (item) => item);
    final first = Object();
    final second = Object();

    expect(field.asc().compare(first, second), 0);
    expect(field.desc().compare(first, second), 0);
    expect(field.asc().compare(1, second), 0);
    expect(field.desc().compare(1, second), 0);
    expect(field.asc().compare(first, 1), 0);
    expect(field.desc().compare(first, 1), 0);
  });

  // `Sort.compare` is the comparator `orderBy` hands to `list.sort`, so two
  // different Comparable kinds reach `compareTo` with a mismatched `other` and
  // throw. That is the documented limitation: a heterogeneous field cannot be
  // sorted, only compared against values of a matching kind.
  test('mixed comparable kinds throw TypeError in compare and orderBy', () {
    final field = Field<Object?, Object?>('value', (item) => item);

    expect(() => field.asc().compare(1, 'a'), throwsA(isA<TypeError>()));
    expect(() => field.desc().compare(1, 'a'), throwsA(isA<TypeError>()));
    expect(
      () => <Object?>[1, 'a', 2].orderBy(field.asc()),
      throwsA(isA<TypeError>()),
    );
  });
}
