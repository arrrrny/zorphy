import 'dart:isolate';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

// Hand-written mirror of what the generator emits for a small entity
// (`id: String`, `qty: int`, `note: String?`) — the fixture the query
// predicate wire tests resolve pointers against.
final class Item {
  final String id;
  final int qty;
  final String? note;

  const Item(this.id, this.qty, [this.note]);
}

final class ItemFields {
  const ItemFields();

  static const id = ZorphyField<Item, String>(
    name: 'id',
    jsonKey: 'id',
    pointer: '/id',
    get: _getId,
    set: _setId,
  );

  static const qty = ZorphyField<Item, int>(
    name: 'qty',
    jsonKey: 'qty',
    pointer: '/qty',
    get: _getQty,
    set: _setQty,
  );

  static const note = ZorphyField<Item, String?>(
    name: 'note',
    jsonKey: 'note',
    pointer: '/note',
    get: _getNote,
    set: _setNote,
  );

  static final List<ZorphyField<Item, Object?>> all = List.unmodifiable([
    id.asObject,
    qty.asObject,
    note.asObject,
  ]);

  static String _getId(Item instance) => instance.id;
  static Item _setId(Item instance, String value) =>
      Item(value, instance.qty, instance.note);

  static int _getQty(Item instance) => instance.qty;
  static Item _setQty(Item instance, int value) =>
      Item(instance.id, value, instance.note);

  static String? _getNote(Item instance) => instance.note;
  static Item _setNote(Item instance, Object? value) =>
      Item(instance.id, instance.qty, value as String?);
}

const _item = Item('a1', 3, 'hello');

ZorphyFilter<Item> _decode(
  Map<String, Object?> wire, {
  int maxDepth = zorphyWireMaxDepth,
  ZorphyFilter<Object?> Function(Map<String, Object?>)? resolveNested,
}) => ZorphyFilter.fromWire<Item>(
  wire,
  (pointer) => ItemFields.all.byPointer(pointer),
  maxDepth: maxDepth,
  resolveNested: resolveNested,
);

/// A valid leaf wrapped in [levels] `not` combinators.
Map<String, Object?> _notChain(int levels) {
  Map<String, Object?> wire = const {'op': 'isNull', 'field': '/note'};
  for (var i = 0; i < levels; i++) {
    wire = {'op': 'not', 'filter': wire};
  }
  return wire;
}

/// A self-referential `not` wire: the filter contains itself.
Map<String, Object?> _cyclicNot() {
  final wire = <String, Object?>{'op': 'not'};
  wire['filter'] = wire;
  return wire;
}

/// A depth-64 diamond DAG (issue #1549): every `and` references the SAME child
/// map twice, so the wire has ~129 distinct nodes but a naive re-traversal
/// explores 2^64 paths. The pre-walk must validate each distinct node once.
Map<String, Object?> _diamond64() {
  Map<String, Object?> shared = {'op': 'isNull', 'field': '/note'};
  for (var i = 0; i < 64; i++) {
    shared = {
      'op': 'and',
      'filters': [shared, shared],
    };
  }
  return shared;
}

/// Worker entry for the #1549 depth-64 test: decodes `args[0]` (a nested wire
/// whose inner is the diamond) in its own isolate and reports 'done' or
/// 'error: …' on `args[1]` (a SendPort). Running it in a worker means a
/// non-terminating pre-walk (the unfixed O(2^64) blowup) cannot block the test
/// runner's event loop or its timeout.
void _diamondDecodeWorker(List<Object?> args) {
  final wire = args[0] as Map<String, Object?>;
  final reply = args[1] as SendPort;
  try {
    ZorphyFilter.fromWire<Object?>(
      wire,
      (pointer) => pointer == '/id' ? _idProbeField : null,
      maxDepth: 100000,
      resolveNested: (inner) => ZorphyFilter.fromWire<Object?>(const {
        'op': 'isNull',
        'field': '/note',
      }, (pointer) => _idProbeField),
    );
    reply.send('done');
  } catch (e) {
    reply.send('error: $e');
  }
}

/// A valid field for the outer `nested` pointer, so the outer decode reaches
/// the pre-walk without the full ItemFields fixture inside the worker.
final ZorphyField<Object?, Object?> _idProbeField =
    ZorphyField<Object?, Object?>(
      name: 'id',
      jsonKey: 'id',
      pointer: '/id',
      get: (instance) => null,
      set: (instance, value) => instance,
    );

void main() {
  group('fromWire validates wire types', () {
    for (final op in <Object?>[
      42,
      <Object?>['eq'],
      <String, Object?>{'nested': 'eq'},
      true,
    ]) {
      test('a non-string op (${op.runtimeType}) is a FormatException', () {
        expect(
          () => _decode({'op': op, 'field': '/id', 'value': 'a1'}),
          throwsFormatException,
        );
      });
    }

    for (final pointer in <Object?>[
      42,
      <Object?>['/id'],
      <String, Object?>{'pointer': '/id'},
    ]) {
      test(
        'a non-string field (${pointer.runtimeType}) is a FormatException',
        () {
          expect(
            () => _decode({'op': 'eq', 'field': pointer, 'value': 'a1'}),
            throwsFormatException,
          );
        },
      );
    }

    test('a non-map child entry is a FormatException', () {
      for (final child in <Object?>[42, 'x', <Object?>[], null]) {
        expect(
          () => _decode({
            'op': 'and',
            'filters': [child],
          }),
          throwsFormatException,
          reason: 'and child $child',
        );
        expect(
          () => _decode({
            'op': 'or',
            'filters': [child],
          }),
          throwsFormatException,
          reason: 'or child $child',
        );
        expect(
          () => _decode({'op': 'not', 'filter': child}),
          throwsFormatException,
          reason: 'not child $child',
        );
      }
    });

    test('a map with a non-String key is a FormatException', () {
      expect(
        () => _decode({
          'op': 'and',
          'filters': [
            <Object?, Object?>{1: 'x'},
          ],
        }),
        throwsFormatException,
      );
      expect(
        () => _decode({
          'op': 'not',
          'filter': <Object?, Object?>{'op': 'isNull', 2: '/note'},
        }),
        throwsFormatException,
      );
      expect(
        () => _decode(
          {
            'op': 'nested',
            'field': '/id',
            'filter': <Object?, Object?>{3: 'x'},
          },
          resolveNested: (wire) =>
              ZorphyFilter.fromWire<Object?>(wire, (pointer) => null),
        ),
        throwsFormatException,
      );
    });

    test('a key-valid map still decodes', () {
      expect(
        _decode({
          'op': 'and',
          'filters': [
            {'op': 'isNotNull', 'field': '/note'},
            {'op': 'eq', 'field': '/id', 'value': 'a1'},
          ],
        }).matches(_item),
        isTrue,
      );
    });
  });

  group('fromWire bounds recursion depth', () {
    test('a chain at maxDepth decodes', () {
      expect(_decode(_notChain(3), maxDepth: 3).matches(_item), isTrue);
    });

    test('a chain at maxDepth + 1 is a FormatException', () {
      expect(() => _decode(_notChain(4), maxDepth: 3), throwsFormatException);
    });

    test('a nested filter counts one level', () {
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': {'op': 'and', 'filters': <Object?>[]},
      };
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
          ZorphyFilter.fromWire<Object?>(inner, (pointer) => null);
      expect(
        () => _decode(wire, maxDepth: 0, resolveNested: resolveNested),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('nesting depth exceeds maxDepth 0'),
          ),
        ),
      );
      expect(
        _decode(wire, maxDepth: 1, resolveNested: resolveNested).matches(_item),
        isTrue,
      );
    });

    test('a nested filter deeper than the remaining budget is rejected', () {
      final wire = <String, Object?>{
        'op': 'not',
        'filter': {'op': 'nested', 'field': '/id', 'filter': _notChain(1)},
      };
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
          ZorphyFilter.fromWire<Object?>(inner, ItemFields.all.byPointer);
      expect(
        () => _decode(wire, maxDepth: 2, resolveNested: resolveNested),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('remaining maxDepth 0'),
          ),
        ),
      );
    });

    test('an and child inside a nested wire counts against the budget', () {
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': {
          'op': 'and',
          'filters': [_notChain(3)],
        },
      };
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
          ZorphyFilter.fromWire<Object?>(inner, ItemFields.all.byPointer);
      expect(
        () => _decode(wire, maxDepth: 4, resolveNested: resolveNested),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('remaining maxDepth 3'),
          ),
        ),
      );
    });

    test(
      'a nested wire sharing one child map across siblings is not cyclic',
      () {
        final leaf = <String, Object?>{'op': 'isNull', 'field': '/note'};
        final wire = <String, Object?>{
          'op': 'nested',
          'field': '/id',
          'filter': {
            'op': 'and',
            'filters': [leaf, leaf],
          },
        };
        ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
            ZorphyFilter.fromWire<Object?>(inner, ItemFields.all.byPointer);
        expect(
          _decode(wire, resolveNested: resolveNested),
          isA<ZorphyNested<Item, Object?>>(),
        );
      },
    );

    test('a wire deeper than the default bound is a FormatException', () {
      expect(
        () => _decode(_notChain(zorphyWireMaxDepth + 1)),
        throwsFormatException,
      );
    });

    test(
      'a cyclic not/and wire is a FormatException, not a stack overflow',
      () {
        expect(() => _decode(_cyclicNot()), throwsFormatException);
        final cyclicAnd = <String, Object?>{'op': 'and'};
        cyclicAnd['filters'] = [cyclicAnd];
        expect(() => _decode(cyclicAnd), throwsFormatException);
      },
    );

    test('a negative maxDepth is an ArgumentError', () {
      expect(
        () => _decode(_notChain(0), maxDepth: -1),
        throwsA(
          isA<ArgumentError>()
              .having((error) => error.name, 'name', 'maxDepth')
              .having(
                (error) => error.message,
                'message',
                'must not be negative',
              ),
        ),
      );
    });

    test('a cyclic nested wire is a FormatException, not a stack overflow', () {
      final wire = <String, Object?>{'op': 'nested', 'field': '/id'};
      wire['filter'] = wire;
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
          ZorphyFilter.fromWire<Object?>(
            inner,
            ItemFields.all.byPointer,
            resolveNested: resolveNested,
          );
      expect(
        () => _decode(wire, resolveNested: resolveNested),
        throwsFormatException,
      );
    });

    test('the depth budget extends across a nested boundary', () {
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': _notChain(3),
      };
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> inner) =>
          ZorphyFilter.fromWire<Object?>(inner, ItemFields.all.byPointer);
      // The nested wire starts one level down; its own depth 3 needs 4.
      expect(
        () => _decode(wire, maxDepth: 3, resolveNested: resolveNested),
        throwsFormatException,
      );
      expect(
        _decode(wire, maxDepth: 4, resolveNested: resolveNested),
        isA<ZorphyNested<Item, Object?>>(),
      );
    });
  });

  group('public wire API', () {
    test('toWire and fromWire speak Map<String, Object?>', () {
      final Map<String, Object?> wire = ItemFields.id.equals('a1').toWire();
      expect(wire, {'field': '/id', 'op': 'eq', 'value': 'a1'});
      expect(_decode(wire).matches(_item), isTrue);
    });

    test('every operator survives a round-trip', () {
      final filters = <ZorphyFilter<Item>>[
        ItemFields.id.equals('a1'),
        ItemFields.id.notEquals('a1'),
        ItemFields.id.isIn(['a1', 'b2']),
        ItemFields.note.isNull(),
        ItemFields.note.isNotNull(),
        ItemFields.qty.lessThan(10),
        ItemFields.qty.lessThanOrEqual(3),
        ItemFields.qty.greaterThan(2),
        ItemFields.qty.greaterThanOrEqual(3),
        ItemFields.id.contains('a'),
        ItemFields.id.startsWith('a'),
        ItemFields.qty.greaterThan(0).or(ItemFields.id.equals('zzz')),
        ItemFields.id.equals('a1').not(),
      ];
      for (final original in filters) {
        final restored = _decode(original.toWire());
        expect(
          restored.matches(_item),
          original.matches(_item),
          reason: '${original.toWire()} mismatches after round-trip',
        );
      }
    });

    test('a sort round-trips and keeps its flags', () {
      const items = [Item('a', 2), Item('b', 1), Item('c', 3)];
      for (final sort in [
        ItemFields.qty.asc(),
        ItemFields.qty.desc(),
        ItemFields.qty.asc(nullsFirst: true),
      ]) {
        final restored = ZorphySort.fromWire<Item>(
          sort.toWire(),
          (pointer) => ItemFields.all.byPointer(pointer),
        );
        expect(
          restored.sort(items).map((i) => i.id).toList(),
          sort.sort(items).map((i) => i.id).toList(),
        );
        expect(restored.descending, sort.descending);
        expect(restored.nullsFirst, sort.nullsFirst);
      }
    });

    test('sort fromWire rejects a non-string field with FormatException', () {
      expect(
        () => ZorphySort.fromWire<Item>(const {
          'field': 42,
        }, (pointer) => ItemFields.all.byPointer(pointer)),
        throwsFormatException,
      );
    });
  });

  group('fromWire rejects non-bool flags', () {
    test('contains fromWire rejects a non-bool caseSensitive', () {
      expect(
        () => _decode({
          'op': 'contains',
          'field': '/id',
          'value': 'a',
          'caseSensitive': 1,
        }),
        throwsFormatException,
      );
      expect(
        () => _decode({
          'op': 'contains',
          'field': '/id',
          'value': 'a',
          'caseSensitive': 'false',
        }),
        throwsFormatException,
      );
      // absent/null defaults to case-sensitive true and still matches
      expect(
        _decode({'op': 'contains', 'field': '/note', 'value': 'ell'})
            .matches(_item),
        isTrue,
      );
      expect(
        _decode({
          'op': 'contains',
          'field': '/note',
          'value': 'ELL',
          'caseSensitive': true,
        }).matches(_item),
        isFalse,
      );
    });

    test('a cyclic nested wire behind an untyped Map child throws before resolveNested', () {
      final untyped = <dynamic, dynamic>{'op': 'not'};
      untyped['filter'] = untyped; // self-cycle, Map<dynamic,dynamic>
      final inner = <String, Object?>{
        'op': 'and',
        'filters': [untyped],
      };
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': inner,
      };
      var nestedCalls = 0;
      ZorphyFilter<Object?> resolveNested(Map<String, Object?> w) {
        nestedCalls++;
        return ZorphyFilter.fromWire<Object?>(w, (pointer) => null);
      }

      expect(
        () => _decode(wire, resolveNested: resolveNested),
        throwsFormatException,
      );
      expect(
        nestedCalls,
        0,
        reason: 'the pre-walk must catch the cycle before decoding',
      );
    });
  });

  group('fromWire linearizes shared DAGs (issue #1549)', () {
    test('a shared depth-64 diamond DAG validates in linear time, not O(2^64)', () async {
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': _diamond64(),
      };
      // The pre-walk under test runs inside the worker; the 10s bound fails
      // the test cleanly if it does not finish (the unfixed O(2^64) blowup)
      // instead of hanging the runner. On the fix it completes in milliseconds.
      final completion = ReceivePort();
      final isolate = await Isolate.spawn(_diamondDecodeWorker, [
        wire,
        completion.sendPort,
      ]);
      final result = await completion.first.timeout(
        const Duration(seconds: 10),
        onTimeout: () => 'TIMEOUT',
      );
      isolate.kill();
      expect(
        result,
        'done',
        reason: result == 'TIMEOUT'
            ? 'the pre-walk did not finish a depth-64 diamond in 10s — the '
                  'O(2^64) blowup is still present (unfixed)'
            : 'the nested decode failed: $result',
      );
    });

    test('a true cycle reachable through a shared node is still rejected', () {
      // D = and(E, E); E = and(D, leaf) — the shared E still leads back to the
      // ancestor D, so this is a real cycle, not a DAG.
      final d = <String, Object?>{'op': 'and'};
      final e = <String, Object?>{'op': 'and'};
      d['filters'] = [e, e];
      e['filters'] = [
        d,
        {'op': 'isNull', 'field': '/note'},
      ];
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': d,
      };
      expect(
        () => _decode(
          wire,
          maxDepth: 100000,
          resolveNested: (inner) => ZorphyFilter.fromWire<Object?>(const {
            'op': 'isNull',
            'field': '/note',
          }, (pointer) => _idProbeField),
        ),
        throwsFormatException,
      );
    });

    test(
      'rejects asymmetric diamond DAG when deeper branch exceeds maxDepth',
      () {
        // Shared chain X has height 3 (not -> not -> not -> isNull).
        // `_checkNestedWire` pops LIFO, so putting deepBranch before
        // shallowBranch visits X first at depth 1 (1 + 3 <= 4, valid) and then
        // revisits X at depth 3 (3 + 3 = 6 > 4, must reject).
        final sharedX = _notChain(3);
        final deepBranch = <String, Object?>{
          'op': 'not',
          'filter': <String, Object?>{'op': 'not', 'filter': sharedX},
        };
        final root = <String, Object?>{
          'op': 'and',
          'filters': [deepBranch, sharedX],
        };
        final wire = <String, Object?>{
          'op': 'nested',
          'field': '/id',
          'filter': root,
        };
        expect(
          () => _decode(
            wire,
            maxDepth: 5,
            resolveNested: (inner) =>
                ZorphyFilter.fromWire<Object?>(inner, ItemFields.all.byPointer),
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('exceeds the remaining maxDepth'),
            ),
          ),
        );
      },
    );

    test('accepts 30-layer diamond DAG within maxDepth in linear time', () {
      Map<String, Object?> shared = <String, Object?>{
        'op': 'isNull',
        'field': '/note',
      };
      for (var i = 0; i < 30; i++) {
        shared = <String, Object?>{
          'op': 'and',
          'filters': [shared, shared],
        };
      }
      final wire = <String, Object?>{
        'op': 'nested',
        'field': '/id',
        'filter': shared,
      };
      expect(
        _decode(
          wire,
          maxDepth: 100,
          resolveNested: (inner) => ZorphyFilter.fromWire<Object?>(const {
            'op': 'isNull',
            'field': '/note',
          }, (pointer) => _idProbeField),
        ),
        isA<ZorphyNested<Item, Object?>>(),
      );
    });
  });
}
