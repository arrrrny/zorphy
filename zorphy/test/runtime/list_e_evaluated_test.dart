// Exercises the v2 `List_E` surface on purpose until 3.9.0 removes it.
// ignore_for_file: deprecated_member_use
import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('List_E construction', () {
    test('wraps the original list and exposes it unchanged', () {
      final source = <int>[1, 2];
      final value = List_E<int>(source);
      expect(value.list, same(source));
      expect(value.toString(), '[1, 2]');
    });

    test('empty creates an empty growable list', () {
      final value = List_E<int>.empty();
      expect(value.list, isEmpty);
      value.add(1);
      expect(value.list, [1]);
    });

    test('filled creates a fixed-length list', () {
      final value = List_E<int>.filled(3, 7);
      expect(value.list, [7, 7, 7]);
      expect(() => value.add(8), throwsUnsupportedError);
    });

    test('growable creates an empty list by default', () {
      final value = List_E<int>.growable();
      expect(value.length, 0);
      value.add(1);
      expect(value.length, 1);
    });

    test('growable creates nullable slots and remains growable', () {
      final value = List_E<String?>.growable(3);
      expect(value.length, 3);
      expect(value.list, [null, null, null]);
      value.add('value');
      expect(value.length, 4);
    });

    test(
      'from copies the iterable and generate calls the generator by index',
      () {
        final source = [1, 2];
        final copied = List_E<int>.from(source);
        source.add(3);
        expect(copied.list, [1, 2]);

        final generated = List_E<int>.generate(3, (index) => index * 2);
        expect(generated.list, [0, 2, 4]);
      },
    );
  });

  group('List_E reads and writes', () {
    test('reports length and emptiness', () {
      final value = List_E<int>.empty();
      expect(value.length, 0);
      expect(value.isEmpty, isTrue);
      expect(value.isNotEmpty, isFalse);
      value.add(1);
      expect(value.length, 1);
      expect(value.isEmpty, isFalse);
      expect(value.isNotEmpty, isTrue);
    });

    test('index get and set mutate the wrapped list', () {
      final value = List_E<int>([1, 2]);
      expect(value[0], 1);
      value[1] = 3;
      expect(value.list, [1, 3]);
      expect(() => value[2], throwsRangeError);
    });

    test('add, addAll, remove, and clear preserve list semantics', () {
      final value = List_E<int>.empty();
      value.add(1);
      value.addAll([2, 3]);
      expect(value.list, [1, 2, 3]);
      expect(value.remove(2), isTrue);
      expect(value.remove(99), isFalse);
      expect(value.list, [1, 3]);
      value.clear();
      expect(value.isEmpty, isTrue);
    });

    test('iterator and insertAll preserve order', () {
      final value = List_E<int>([1, 4]);
      value.insertAll(1, [2, 3]);
      final iterator = value.iterator;
      final iterated = <int>[];
      while (iterator.moveNext()) {
        iterated.add(iterator.current);
      }
      expect(iterated, [1, 2, 3, 4]);
    });

    test('removeRange deletes the half-open range', () {
      final value = List_E<int>([0, 1, 2, 3, 4]);
      value.removeRange(1, 4);
      expect(value.list, [0, 4]);
    });

    test('sort supports default and custom ordering', () {
      final values = List_E<int>([3, 1, 2]);
      values.sort();
      expect(values.list, [1, 2, 3]);
      values.sort((a, b) => b.compareTo(a));
      expect(values.list, [3, 2, 1]);
    });
  });

  group('List_E functional operations', () {
    test('map and where return new wrappers without mutating the source', () {
      final source = List_E<int>([1, 2, 3, 4]);
      final mapped = source.map((value) => value * 2);
      final filtered = source.where((value) => value.isEven);

      expect(mapped.list, [2, 4, 6, 8]);
      expect(filtered.list, [2, 4]);
      expect(identical(mapped, source), isFalse);
      expect(identical(filtered, source), isFalse);
      expect(source.list, [1, 2, 3, 4]);
    });

    test('take and skip handle zero, interior, and oversized counts', () {
      final source = List_E<int>([1, 2, 3, 4]);
      expect(source.take(0).list, isEmpty);
      expect(source.take(2).list, [1, 2]);
      expect(source.take(99).list, [1, 2, 3, 4]);
      expect(source.skip(0).list, [1, 2, 3, 4]);
      expect(source.skip(2).list, [3, 4]);
      expect(source.skip(99).list, isEmpty);
    });
  });

  group('List_E value equality', () {
    test('identity, equal contents, and equal hashes agree', () {
      final first = List_E<int>([1, 2, 3]);
      final second = List_E<int>([1, 2, 3]);
      expect(first, equals(first));
      expect(first, equals(second));
      expect(second, equals(first));
      expect(first.hashCode, second.hashCode);
      expect({first, second}, hasLength(1));
    });

    test('order, length, generic type, and unrelated objects differ', () {
      final value = List_E<int>([1, 2]);
      expect(value, isNot(equals(List_E<int>([2, 1]))));
      expect(value, isNot(equals(List_E<int>([1]))));
      expect(value, isNot(equals(List_E<num>([1, 2]))));
      expect(value, isNot(equals(Object())));
    });

    test('duplicate elements are compared by position', () {
      final left = List_E<int>([1, 1, 2]);
      final right = List_E<int>([1, 2, 2]);
      expect(left == right, isFalse);
      expect(right == left, isFalse);
    });

    test('null elements compare by position', () {
      expect(List_E<int?>([null, 1]), equals(List_E<int?>([null, 1])));
      expect(List_E<int?>([null, 1]), isNot(equals(List_E<int?>([1, null]))));
    });
  });
}
