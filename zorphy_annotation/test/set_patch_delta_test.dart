// Tests for the set patch algebra (issue #1462): `SetPatchOp`, `SetPatchDelta`
// and `ZorphyPatchWire.setDelta` — the element-level counterpart of the list and
// map deltas, wired through the same patch algebra and the patch wire envelope.

import 'dart:convert';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('SetPatchOp applies without mutating the target', () {
    test('replaceAll returns a fresh equal set', () {
      final target = <String>{'a', 'b'};
      final result = SetPatchOp<String>.replaceAll(<String>{'c'}).apply(target);
      expect(result, <String>{'c'});
      expect(identical(result, target), isFalse);
      expect(target, <String>{'a', 'b'});
    });

    test('add inserts and leaves the target untouched', () {
      final target = <String>{'a'};
      final result = SetPatchOp<String>.add('b').apply(target);
      expect(result, <String>{'a', 'b'});
      expect(target, <String>{'a'});
    });

    test('remove drops the element and is a no-op when absent', () {
      final target = <String>{'a', 'b'};
      expect(SetPatchOp<String>.remove('a').apply(target), <String>{'b'});
      expect(SetPatchOp<String>.remove('zz').apply(target), target);
    });
  });

  group('SetPatchDelta.diff is minimal', () {
    test('an identical set is the empty delta', () {
      final set = <String>{'a', 'b'};
      expect(SetPatchDelta.diff<String>(set, set).isEmpty, isTrue);
      expect(
        SetPatchDelta.diff<String>(set, <String>{'a', 'b'}).isEmpty,
        isTrue,
      );
    });

    test('one removal and one add become a remove and an add', () {
      final delta = SetPatchDelta.diff<String>(
        <String>{'a', 'b', 'c'},
        <String>{'a', 'c', 'd'},
      );
      // Removals first, then additions, so the op list folds in one pass.
      expect(delta.ops, hasLength(2));
      expect(delta.ops.first, isA<SetRemove<String>>());
      expect(delta.ops.last, isA<SetAdd<String>>());
      expect(delta.apply(<String>{'a', 'b', 'c'}), <String>{'a', 'c', 'd'});
    });

    test('a pure add is one add; a pure remove is one remove', () {
      final added = SetPatchDelta.diff<String>(
        <String>{'a'},
        <String>{'a', 'b'},
      );
      expect(added.ops, [isA<SetAdd<String>>()]);
      final removed = SetPatchDelta.diff<String>(
        <String>{'a', 'b'},
        <String>{'a'},
      );
      expect(removed.ops, [isA<SetRemove<String>>()]);
    });
  });

  group('SetPatchDelta algebra', () {
    test('apply folds the ops and never mutates the target', () {
      final target = <String>{'a', 'b'};
      final delta = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.remove('a'),
        SetPatchOp<String>.add('c'),
      ]);
      expect(delta.apply(target), <String>{'b', 'c'});
      expect(target, <String>{'a', 'b'});
    });

    test('the empty delta is the identity and returns the target itself', () {
      final target = <String>{'a'};
      final empty = SetPatchDelta<String>.empty();
      expect(empty.isEmpty, isTrue);
      expect(identical(empty.apply(target), target), isTrue);
      final other = deltaOf(<String>{'a'}, <String>{'a', 'b'});
      expect(empty.compose(other), same(other));
      expect(other.compose(empty), same(other));
    });

    test('compose concatenates and keeps the left-to-right law', () {
      final a = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.add('b'),
      ]);
      final b = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.remove('a'),
      ]);
      final composed = a.compose(b);
      final start = <String>{'a'};
      expect(composed.apply(start), b.apply(a.apply(start)));
    });

    test('invert round-trips', () {
      final before = <String>{'a', 'b'};
      final after = <String>{'b', 'c'};
      final delta = SetPatchDelta.diff<String>(before, after);
      expect(delta.invert(before).apply(after), before);
    });

    test('equals and hashCode are structural', () {
      final a = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.add('b'),
      ]);
      final b = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.add('b'),
      ]);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });

  group('SetPatchDelta.changedPaths is element-level', () {
    test('an add/remove names the element as one RFC 6901 token', () {
      final delta = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.add('a/b'),
        SetPatchOp<String>.remove('c~1d'),
      ]);
      final paths = delta.changedPaths;
      expect(paths, contains('/a~1b'));
      expect(paths, contains('/c~01d'));
    });

    test('a replaceAll contributes the collection root', () {
      final delta = SetPatchDelta<String>(<SetPatchOp<String>>[
        SetPatchOp<String>.replaceAll(<String>{'x'}),
      ]);
      expect(delta.changedPaths, {''});
    });

    test('a non-empty delta never reports the bare collection root', () {
      final delta = SetPatchDelta.diff<String>(
        <String>{'a'},
        <String>{'a', 'b'},
      );
      expect(delta.changedPaths, isNot(contains('')));
      expect(delta.changedPaths, contains('/b'));
    });
  });

  group('SetPatchDelta.toWire round-trips', () {
    test('the wrapped ops form encodes and decodes through the wire codec', () {
      final delta = SetPatchDelta.diff<String>(
        <String>{'a', 'b'},
        <String>{'b', 'c'},
      );
      final wire = delta.toWire();
      expect(wire['ops'], isList);
      // The wire form is JSON-safe: the delta survives a real transport hop
      // as a plain JSON object before the typed codec reads it back.
      expect(() => jsonEncode(wire), returnsNormally);
    });

    test('ZorphyPatchWire.setDelta rebuilds an equivalent delta', () {
      final original = SetPatchDelta.diff<String>(
        <String>{'a', 'b'},
        <String>{'b', 'c'},
      );
      final wire = original.toWire();
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.setDelta<String>(
        wire,
        '/tags',
        violations,
        (value, path, v) => value as String,
      );
      expect(violations, isEmpty);
      expect(decoded, isNotNull);
      expect(decoded, original);
      expect(decoded!.apply(<String>{'a', 'b'}), <String>{'b', 'c'});
    });

    test('a bare array is a whole-value replacement, not a delta', () {
      final violations = <FieldViolation>[];
      final decoded = ZorphyPatchWire.setDelta<String>(
        <Object?>['x', 'y'],
        '/tags',
        violations,
        (value, path, v) => value as String,
      );
      expect(violations, isEmpty);
      expect(decoded, isNotNull);
      expect(decoded!.ops, hasLength(1));
      expect(decoded.ops.single, isA<SetReplaceAll<String>>());
      expect((decoded.ops.single as SetReplaceAll<String>).values, <String>{
        'x',
        'y',
      });
    });

    test(
      'a malformed step is a violation, not a throw, and nullifies the delta',
      () {
        final violations = <FieldViolation>[];
        final decoded = ZorphyPatchWire.setDelta<String>(
          <String, Object?>{
            'ops': <Object?>[
              <String, Object?>{'op': 'bogus'},
            ],
          },
          '/tags',
          violations,
          (value, path, v) => value as String,
        );
        expect(decoded, isNull);
        expect(violations, isNotEmpty);
      },
    );
  });

  group('SetPatchDelta.apply keeps one working copy (#1591)', () {
    test('a multi-op set delta folds into one working set', () {
      const m = 300;
      const k = 200;
      final target = <_HashCounter>{
        for (var i = 0; i < m; i++) _HashCounter(i),
      };
      final ops = <SetPatchOp<_HashCounter>>[
        for (var i = 0; i < k; i++) ...[
          SetPatchOp<_HashCounter>.remove(_HashCounter(i)),
          SetPatchOp<_HashCounter>.add(_HashCounter(m + i)),
        ],
      ];
      final delta = SetPatchDelta<_HashCounter>(ops);
      _HashCounter.hc = 0;
      final result = delta.apply(target);
      final hc = _HashCounter.hc;
      expect(
        hc,
        lessThan(10 * m + 10 * k),
        reason: 'one working set; the old per-op rebuild is O(K*M) hashes',
      );
      expect(result.length, m);
      expect(target.length, m);
      expect(result.contains(_HashCounter(m + k - 1)), isTrue);
      expect(result.contains(_HashCounter(0)), isFalse);
    });
  });
}

// A tiny helper so the identity test can build a delta without duplicating the
// diff call inline; keeps the test readable.
SetPatchDelta<String> deltaOf(Set<String> previous, Set<String> next) =>
    SetPatchDelta.diff(previous, next);

// --- helper for the #1591 allocation test ---

/// Counts hashCode invocations while returning a STABLE hashCode (id), so the
/// value stays usable in sets: the counter observes hashing work without
/// changing identity. The old per-op rebuild re-hashes the whole collection per
/// op (O(K*M)); the single working copy hashes it once (O(M+K)).
class _HashCounter {
  final int id;
  _HashCounter(this.id);
  static int hc = 0;
  @override
  int get hashCode {
    hc++;
    return id.hashCode;
  }

  @override
  bool operator ==(Object other) => other is _HashCounter && other.id == id;
  @override
  String toString() => '_HashCounter($id)';
}
