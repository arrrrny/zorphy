import 'dart:collection';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

/// A `Set` that counts how many times its contents are MATERIALIZED.
///
/// `_setEquals` compares element by element and needs an indexable view of the
/// right-hand set. Building that view once is O(n); building it inside the
/// element loop is O(n) allocations for an O(n²) total — correct, but wasteful
/// for exactly the sets this comparator exists to serve (value fields holding
/// nested collections). Transparent to [ZorphyCollections] because it IS a
/// `Set`, so the comparator cannot tell it apart from a literal.
final class CountingSet<T> extends SetBase<T> {
  CountingSet(Iterable<T> elements) : _inner = elements.toSet();

  final Set<T> _inner;

  /// How many times [toList] was called — i.e. how many times the comparator
  /// materialized this set.
  int toListCalls = 0;

  @override
  bool add(T value) => _inner.add(value);

  @override
  bool contains(Object? element) => _inner.contains(element);

  @override
  Iterator<T> get iterator => _inner.iterator;

  @override
  int get length => _inner.length;

  @override
  T? lookup(Object? element) => _inner.lookup(element);

  @override
  bool remove(Object? value) => _inner.remove(value);

  @override
  Set<T> toSet() => _inner.toSet();

  @override
  List<T> toList({bool growable = true}) {
    toListCalls++;
    return _inner.toList(growable: growable);
  }
}

/// Nested collections whose `==` is identity, so every element takes the deep
/// scan and none is short-circuited by the exact-match fast path.
Set<Object?> _nested(int count) => <Object?>{
  for (var i = 0; i < count; i++) <String, Object?>{'k': i},
};

void main() {
  group('set equality materializes its right-hand side once', () {
    test('three unmatcheable elements cost exactly one materialization', () {
      final left = _nested(3);
      final right = CountingSet<Object?>(_nested(3));

      expect(
        ZorphyCollections.equals(left, right),
        isTrue,
        reason: 'the sets hold equal nested maps',
      );
      expect(
        right.toListCalls,
        1,
        reason:
            'the comparator must build its indexable view ONCE per comparison, '
            'not once per element',
      );
    });

    test('the worst case for the scan also materializes once', () {
      // Reverse order forces every element to scan past the earlier candidates
      // before matching: the pathological case for a naive first-match scan.
      const count = 200;
      final left = <Object?>{
        for (var i = 0; i < count; i++) <Object?>[i],
      };
      final rightValues = <Object?>{
        for (var i = count - 1; i >= 0; i--) <Object?>[i],
      };
      final right = CountingSet<Object?>(rightValues);

      expect(ZorphyCollections.equals(left, right), isTrue);
      expect(
        right.toListCalls,
        1,
        reason: 'one comparison, one materialization, regardless of size',
      );
    });

    test('a mismatched set of equal size still materializes once', () {
      final left = <Object?>{
        <String, Object?>{'k': 0},
        <String, Object?>{'k': 1},
        <String, Object?>{'k': 2},
      };
      final right = CountingSet<Object?>(<Object?>{
        <String, Object?>{'k': 0},
        <String, Object?>{'k': 1},
        <String, Object?>{'k': 3},
      });

      expect(ZorphyCollections.equals(left, right), isFalse);
      expect(
        right.toListCalls,
        1,
        reason: 'the scan ran, so the view is built once and rejected',
      );
    });

    test('a size mismatch short-circuits before materializing anything', () {
      final right = CountingSet<Object?>(_nested(3));
      final left = <Object?>{
        ..._nested(3),
        <String, Object?>{'k': 'extra'},
      };

      expect(ZorphyCollections.equals(left, right), isFalse);
      expect(
        right.toListCalls,
        0,
        reason:
            'unequal lengths settle the question, so the comparator must not '
            'build a view at all',
      );
    });
  });

  group('the scan it drives stays correct', () {
    test('membership, not order, decides equality', () {
      final forward = <Object?>{
        <Object?>[1],
        <Object?>[2],
        <Object?>[3],
      };
      final backward = <Object?>{
        <Object?>[3],
        <Object?>[2],
        <Object?>[1],
      };
      expect(ZorphyCollections.equals(forward, backward), isTrue);
      expect(
        ZorphyCollections.hash(forward),
        ZorphyCollections.hash(backward),
        reason: 'set hashing is unordered, so it agrees with the comparison',
      );
    });

    test('one differing member is still caught, in both directions', () {
      final a = <Object?>{
        <Object?>[1],
        <Object?>[2],
      };
      final b = <Object?>{
        <Object?>[1],
        <Object?>[3],
      };
      expect(ZorphyCollections.equals(a, b), isFalse);
      expect(ZorphyCollections.equals(b, a), isFalse);
    });

    test('two deep-equal members must consume two candidates', () {
      // Both left members deep-equal the SAME right member; the second must not
      // reuse it, so the sets differ.
      final shared = <Object?>[7];
      final left = <Object?>{
        shared,
        <Object?>[7],
      };
      final right = <Object?>{
        <Object?>[7],
        <Object?>[9],
      };
      expect(ZorphyCollections.equals(left, right), isFalse);
    });
  });
}
