// ZorphyKeySort (zorphy#997): a composite identity orders lexicographically
// by its declared component order, with per-component semantics identical to
// ZorphySort (natural order, bool, enum) and direction-independent null
// placement.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum _Kind { first, second }

final class _Row {
  const _Row(this.a, this.b);
  final Object? a;
  final Object? b;

  @override
  String toString() => '_Row($a, $b)';
}

ZorphyField<_Row, Object?> _fieldA() => ZorphyField<_Row, Object?>(
  name: 'a',
  jsonKey: 'a',
  pointer: '/a',
  get: (row) => row.a,
  set: (row, value) => row,
);

ZorphyField<_Row, Object?> _fieldB() => ZorphyField<_Row, Object?>(
  name: 'b',
  jsonKey: 'b',
  pointer: '/b',
  get: (row) => row.b,
  set: (row, value) => row,
);

void main() {
  group('ZorphyKeySort', () {
    final byAB = ZorphyKeySort<_Row>(components: [_fieldA(), _fieldB()]);

    test('an empty component list is a tie', () {
      const sort = ZorphyKeySort<_Row>(components: []);
      expect(sort.compare(const _Row(1, 2), const _Row(3, 4)), 0);
    });

    test('equal components are a tie', () {
      expect(byAB.compare(const _Row(1, 'x'), const _Row(1, 'x')), 0);
    });

    test('the first differing component decides', () {
      expect(byAB.compare(const _Row(1, 'z'), const _Row(2, 'a')), lessThan(0));
      expect(
        byAB.compare(const _Row(2, 'a'), const _Row(1, 'z')),
        greaterThan(0),
      );
    });

    test('a tie on the first component falls through to the next', () {
      expect(byAB.compare(const _Row(1, 'a'), const _Row(1, 'b')), lessThan(0));
      expect(
        byAB.compare(const _Row(1, 'b'), const _Row(1, 'a')),
        greaterThan(0),
      );
    });

    test('descending reverses a non-null ordering', () {
      final desc = ZorphyKeySort<_Row>(
        components: [_fieldA(), _fieldB()],
        descending: true,
      );
      expect(
        desc.compare(const _Row(1, 'z'), const _Row(2, 'a')),
        greaterThan(0),
      );
      expect(desc.compare(const _Row(2, 'a'), const _Row(1, 'z')), lessThan(0));
    });

    test('two null components tie and fall through', () {
      expect(
        byAB.compare(const _Row(null, 'a'), const _Row(null, 'b')),
        lessThan(0),
      );
    });

    test('a null sorts last by default and first with nullsFirst', () {
      expect(byAB.compare(const _Row(null, 'a'), const _Row(1, 'a')), 1);
      expect(byAB.compare(const _Row(1, 'a'), const _Row(null, 'a')), -1);
      final nullsFirst = ZorphyKeySort<_Row>(
        components: [_fieldA(), _fieldB()],
        nullsFirst: true,
      );
      expect(nullsFirst.compare(const _Row(null, 'a'), const _Row(1, 'a')), -1);
      expect(nullsFirst.compare(const _Row(1, 'a'), const _Row(null, 'a')), 1);
    });

    test('null placement does not flip with descending', () {
      final desc = ZorphyKeySort<_Row>(
        components: [_fieldA(), _fieldB()],
        descending: true,
      );
      expect(desc.compare(const _Row(null, 'a'), const _Row(1, 'a')), 1);
      expect(desc.compare(const _Row(1, 'a'), const _Row(null, 'a')), -1);
    });

    test('booleans order false before true', () {
      expect(
        byAB.compare(const _Row(false, 0), const _Row(true, 0)),
        lessThan(0),
      );
      expect(
        byAB.compare(const _Row(true, 0), const _Row(false, 0)),
        greaterThan(0),
      );
      expect(byAB.compare(const _Row(true, 0), const _Row(true, 0)), 0);
    });

    test('enums order by declaration index', () {
      expect(
        byAB.compare(const _Row(_Kind.first, 0), const _Row(_Kind.second, 0)),
        lessThan(0),
      );
      expect(
        byAB.compare(const _Row(_Kind.second, 0), const _Row(_Kind.first, 0)),
        greaterThan(0),
      );
    });

    test('a non-comparable component ties instead of throwing', () {
      final a = Object();
      final b = Object();
      expect(
        byAB.compare(_Row(a, 'same'), _Row(b, 'same')),
        0,
        reason: 'no ordering exists, so the component is a tie',
      );
    });

    test('sort orders a list', () {
      final rows = [const _Row(2, 'a'), const _Row(1, 'b'), const _Row(1, 'a')];
      expect(byAB.sort(rows).map((row) => '${row.a}${row.b}'), [
        '1a',
        '1b',
        '2a',
      ]);
    });
  });
}
