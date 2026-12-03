import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('describe and scalar decoders', () {
    test('describe clips only values longer than 60 characters', () {
      expect(ZorphyPatchWire.describe(null), 'null');
      expect(ZorphyPatchWire.describe('short'), 'String ("short")');
      expect(ZorphyPatchWire.describe(3), 'int ("3")');
      final sixty = 'a' * 60;
      final sixtyOne = 'a' * 61;
      expect(ZorphyPatchWire.describe(sixty), 'String ("$sixty")');
      expect(ZorphyPatchWire.describe(sixtyOne), 'String ("${'a' * 60}…")');
    });

    test('as handles nullable null, typed values, and exact violations', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.as<int>(7, '/n', violations), 7);
      expect(ZorphyPatchWire.as<String?>('x', '/s', violations), 'x');
      expect(
        ZorphyPatchWire.as<String?>(null, '/s', violations, nullable: true),
        isNull,
      );
      expect(violations, isEmpty);
      expect(ZorphyPatchWire.as<int>(null, '/n', violations), isNull);
      expect(
        violations.single,
        const FieldViolation(path: '/n', expected: 'int', actual: 'null'),
      );
      violations.clear();
      expect(ZorphyPatchWire.as<int>('bad', '/n', violations), isNull);
      expect(
        violations.single,
        const FieldViolation(
          path: '/n',
          expected: 'int',
          actual: 'String ("bad")',
        ),
      );
    });

    test('asNum and asDouble preserve numbers and reject other shapes', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.asNum(9007199254740993, '/n', violations),
        9007199254740993,
      );
      expect(ZorphyPatchWire.asDouble(1, '/d', violations), 1.0);
      expect(ZorphyPatchWire.asDouble(2.5, '/d', violations), 2.5);
      expect(violations, isEmpty);
      expect(ZorphyPatchWire.asNum('1', '/n', violations), isNull);
      expect(
        violations.last,
        const FieldViolation(
          path: '/n',
          expected: 'num',
          actual: 'String ("1")',
        ),
      );
      violations.clear();
      expect(ZorphyPatchWire.asDouble('1.5', '/d', violations), isNull);
      expect(
        violations.last,
        const FieldViolation(
          path: '/d',
          expected: 'double',
          actual: 'String ("1.5")',
        ),
      );
    });

    test(
      'asDateTime accepts valid forms and rejects normalized calendar overflow',
      () {
        final violations = <FieldViolation>[];
        final date = DateTime.utc(2026, 11, 22, 10, 30, 15, 123, 456);
        expect(ZorphyPatchWire.asDateTime(date, '/t', violations), date);
        expect(
          ZorphyPatchWire.asDateTime(
            '2026-11-22T10:30:15.123456Z',
            '/t',
            violations,
          ),
          date,
        );
        expect(
          ZorphyPatchWire.asDateTime('2026-11-22 10:30', '/t', violations),
          DateTime(2026, 11, 22, 10, 30),
        );
        expect(
          ZorphyPatchWire.asDateTime('2026-11-22', '/t', violations),
          DateTime(2026, 11, 22),
        );
        expect(violations, isEmpty);
        for (final corrupt in const [
          '2020-01-42',
          '2020-13-01',
          '2020-00-10',
          '2020-01-00',
          '2020-02-30T10:00:00.123Z',
          '2020-01-01T25:00:00Z',
          '2020-01-01T10:60:00Z',
          '2020-01-01T10:00:60Z',
          'not-a-date',
        ]) {
          violations.clear();
          expect(ZorphyPatchWire.asDateTime(corrupt, '/t', violations), isNull);
          expect(violations.single.path, '/t');
        }
        violations.clear();
        expect(ZorphyPatchWire.asDateTime(7, '/t', violations), isNull);
        expect(
          violations.single,
          const FieldViolation(
            path: '/t',
            expected: 'DateTime (ISO-8601 String)',
            actual: 'int ("7")',
          ),
        );
      },
    );

    test('enumByName accepts only listed enum instances and exact names', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.enumByName(
          _Status.values,
          _Status.active,
          '/s',
          violations,
        ),
        _Status.active,
      );
      expect(
        ZorphyPatchWire.enumByName(_Status.values, 'paused', '/s', violations),
        _Status.paused,
      );
      expect(violations, isEmpty);
      expect(
        ZorphyPatchWire.enumByName(_Status.values, 'other', '/s', violations),
        isNull,
      );
      expect(
        violations.last,
        const FieldViolation(
          path: '/s',
          expected: 'one of: active, paused',
          actual: 'String ("other")',
        ),
      );
      violations.clear();
      expect(
        ZorphyPatchWire.enumByName(_Status.values, 1, '/s', violations),
        isNull,
      );
      expect(violations.last.actual, 'int ("1")');
    });

    test('asObject refuses non-string-keyed maps and other shapes', () {
      final violations = <FieldViolation>[];
      final map = <String, Object?>{'a': 1};
      expect(ZorphyPatchWire.asObject(map, '/m', violations), same(map));
      expect(violations, isEmpty);
      expect(
        ZorphyPatchWire.asObject(<int, Object?>{1: 'a'}, '/m', violations),
        isNull,
      );
      expect(
        violations.last,
        const FieldViolation(
          path: '/m',
          expected: 'Map<String, Object?>',
          actual: '_Map<int, Object?> ("{1: a}")',
        ),
      );
    });
  });

  group('paths and envelope helpers', () {
    test('pointerToken and requireMember produce RFC 6901 paths', () {
      expect(ZorphyPatchWire.pointerToken('a/b~c'), 'a~1b~0c');
      expect(ZorphyPatchWire.pointerToken(7), '7');
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.requireMember(
          const {'value': null},
          'value',
          '/p',
          violations,
        ),
        isTrue,
      );
      expect(violations, isEmpty);
      expect(
        ZorphyPatchWire.requireMember(const {}, 'value', '/p', violations),
        isFalse,
      );
      expect(
        violations.single,
        const FieldViolation(
          path: '/p/value',
          expected: 'member value',
          actual: 'missing',
        ),
      );
    });

    test('prefix re-paths every field and preserves metadata', () {
      final input = [
        FieldViolation(
          path: '/child',
          expected: 'int',
          actual: 'String ("bad")',
          code: 'max_depth_exceeded',
        ),
      ];
      final prefixed = ZorphyPatchWire.prefix(input, '/parent');
      expect(prefixed.single.path, '/parent/child');
      expect(prefixed.single.expected, 'int');
      expect(prefixed.single.actual, 'String ("bad")');
      expect(prefixed.single.code, 'max_depth_exceeded');
      expect(input.single.path, '/child');
    });

    test('envelope metadata readers distinguish strings from other values', () {
      expect(ZorphyPatchWire.sharedPatchKind, 'shared');
      expect(ZorphyPatchWire.reservedEnvelopeKeys, {
        'entityType',
        'patchKind',
        'ops',
        'principalKey',
      });
      expect(
        ZorphyPatchWire.patchKindOf(const {'patchKind': 'shared'}),
        'shared',
      );
      expect(ZorphyPatchWire.patchKindOf(const {'patchKind': 1}), isNull);
      expect(
        ZorphyPatchWire.entityTypeOf(const {'entityType': 'Entity'}),
        'Entity',
      );
      expect(ZorphyPatchWire.entityTypeOf(const {}), isNull);
      expect(ZorphyPatchWire.principalKeyOf(const {'principalKey': 7}), 7);
      expect(ZorphyPatchWire.principalKeyOf(const {}), isNull);
    });

    test('opsOf and opsPathOf support bare maps and complete envelopes', () {
      final violations = <FieldViolation>[];
      final bare = <String, Object?>{'title': 'x'};
      expect(ZorphyPatchWire.opsOf(bare, '', violations), same(bare));
      expect(ZorphyPatchWire.opsPathOf(bare), '');
      final ops = <String, Object?>{'title': 'x'};
      expect(
        ZorphyPatchWire.opsOf(
          {'patchKind': 'shared', 'ops': ops},
          '',
          violations,
        ),
        same(ops),
      );
      expect(ZorphyPatchWire.opsPathOf(const {'patchKind': 'shared'}), '/ops');
      expect(ZorphyPatchWire.opsPathOf({'ops': ops}), '/ops');
      violations.clear();
      expect(
        ZorphyPatchWire.opsOf(const {'patchKind': 'shared'}, '', violations),
        isNull,
      );
      expect(violations.single.path, '/ops');
      violations.clear();
      expect(
        ZorphyPatchWire.opsOf(const {'ops': null}, '', violations),
        isNull,
      );
      expect(violations.single.path, '/ops');
      expect(violations.single.actual, 'null');
      violations.clear();
      expect(ZorphyPatchWire.opsOf(const {'ops': 7}, '', violations), isNull);
      expect(violations.single.expected, 'Map<String, Object?>');
    });

    test('fieldValue unwraps only PatchWireSet', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.fieldValue(const PatchWireSet(null), '/v', violations),
        isNull,
      );
      expect(
        ZorphyPatchWire.fieldValue(const PatchWireSet(7), '/v', violations),
        7,
      );
      expect(ZorphyPatchWire.fieldValue(const {'op': 7}, '/v', violations), {
        'op': 7,
      });
      expect(ZorphyPatchWire.fieldValue(7, '/v', violations), 7);
      expect(violations, isEmpty);
      expect(const PatchWireReplacement(null).value, isNull);
    });
  });

  group('listDelta', () {
    test('raw lists become replaceAll and preserve nullable elements', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<String?>(
        const ['a', null],
        '/items',
        violations,
        _decodeNullableString,
      );
      expect(violations, isEmpty);
      expect(delta!.apply(const []), ['a', null]);
      expect(delta.ops, hasLength(1));
    });

    test('raw list failures nullify the whole read with indexed paths', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<int>(
        const [1, 'bad', 3],
        '/items',
        violations,
        _decodeInt,
      );
      expect(delta, isNull);
      expect(violations.single.path, '/items/1');
    });

    test('rejects missing or malformed ops containers', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.listDelta<int>(7, '/items', violations, _decodeInt),
        isNull,
      );
      expect(violations.single.expected, 'Map<String, Object?>');
      violations.clear();
      expect(
        ZorphyPatchWire.listDelta<int>(
          <String, Object?>{},
          '/items',
          violations,
          _decodeInt,
        ),
        isNull,
      );
      expect(violations.single.path, '/items/ops');
      violations.clear();
      expect(
        ZorphyPatchWire.listDelta<int>(
          const {'ops': 7},
          '/items',
          violations,
          _decodeInt,
        ),
        isNull,
      );
      expect(violations.single.expected, 'List<Object?>');
    });

    test('decodes replaceAll, append, removeAt, and updateAt in order', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.listDelta<int>(
        const {
          'ops': [
            {
              'op': 'replaceAll',
              'items': [1, 2],
            },
            {'op': 'append', 'item': 3},
            {'op': 'removeAt', 'index': 0},
            {'op': 'updateAt', 'index': 1, 'item': 9},
          ],
        },
        '/items',
        violations,
        _decodeInt,
      );
      expect(violations, isEmpty);
      expect(delta!.apply(const [99]), [2, 9]);
    });

    test(
      'validates required members, item types, indexes, and unknown ops',
      () {
        final cases = <List<Object?>>[
          [
            {'op': 'replaceAll'},
          ],
          [
            {'op': 'replaceAll', 'items': 7},
          ],
          [
            {'op': 'append'},
          ],
          [
            {'op': 'removeAt'},
          ],
          [
            {'op': 'removeAt', 'index': '0'},
          ],
          [
            {'op': 'updateAt', 'index': 0},
          ],
          [
            {'op': 'bogus'},
          ],
          [7],
        ];
        for (final ops in cases) {
          final violations = <FieldViolation>[];
          expect(
            ZorphyPatchWire.listDelta<int>(
              {'ops': ops},
              '/items',
              violations,
              _decodeInt,
            ),
            isNull,
            reason: '$ops must fail closed',
          );
          expect(violations, isNotEmpty, reason: '$ops must name a violation');
        }
      },
    );

    test('reports exact list operation violation paths', () {
      final cases = <(List<Object?>, String)>[
        (
          [
            {'op': 'replaceAll', 'items': 7},
          ],
          '/items/ops/0/items',
        ),
        (
          [
            {
              'op': 'replaceAll',
              'items': ['bad'],
            },
          ],
          '/items/ops/0/items/0',
        ),
        (
          [
            {'op': 'append', 'item': 'bad'},
          ],
          '/items/ops/0/item',
        ),
        (
          [
            {'op': 'append'},
          ],
          '/items/ops/0/item',
        ),
        (
          [
            {'op': 'updateAt', 'index': 0, 'item': 'bad'},
          ],
          '/items/ops/0/item',
        ),
        (
          [
            {'op': 'removeAt', 'index': 'bad'},
          ],
          '/items/ops/0/index',
        ),
      ];
      for (final (ops, path) in cases) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.listDelta<int>(
            {'ops': ops},
            '/items',
            violations,
            _decodeInt,
          ),
          isNull,
        );
        expect(violations.single.path, path, reason: '$ops');
      }
    });

    test(
      'tracks known length and rejects negative or out-of-range indexes',
      () {
        final violations = <FieldViolation>[];
        final delta = ZorphyPatchWire.listDelta<int>(
          const {
            'ops': [
              {
                'op': 'replaceAll',
                'items': [1],
              },
              {'op': 'append', 'item': 2},
              {'op': 'removeAt', 'index': 1},
            ],
          },
          '/items',
          violations,
          _decodeInt,
        );
        expect(violations, isEmpty);
        expect(delta!.apply(const []), [1]);
        for (final index in [-1, 1, 99]) {
          violations.clear();
          expect(
            ZorphyPatchWire.listDelta<int>(
              {
                'ops': [
                  {
                    'op': 'replaceAll',
                    'items': [1],
                  },
                  {'op': 'removeAt', 'index': index},
                ],
              },
              '/items',
              violations,
              _decodeInt,
            ),
            isNull,
          );
          expect(violations.last.path, '/items/ops/1/index');
          expect(violations.last.expected, 'int in 0..0');
        }
        violations.clear();
        expect(
          ZorphyPatchWire.listDelta<int>(
            const {
              'ops': [
                {
                  'op': 'replaceAll',
                  'items': [1, 2],
                },
                {'op': 'removeAt', 'index': 0},
                {'op': 'removeAt', 'index': 1},
              ],
            },
            '/items',
            violations,
            _decodeInt,
          ),
          isNull,
        );
        expect(violations.single.path, '/items/ops/2/index');
      },
    );

    test('unknown length still rejects negative indexes', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.listDelta<int>(
          const {
            'ops': [
              {'op': 'removeAt', 'index': -1},
            ],
          },
          '/items',
          violations,
          _decodeInt,
        ),
        isNull,
      );
      expect(violations.single.expected, 'non-negative int');
    });
  });

  group('listValue and mapValue', () {
    test('listValue is all-or-nothing and preserves nullable elements', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.listValue<String?>(
          const ['a', null],
          '/items',
          violations,
          _decodeNullableString,
        ),
        ['a', null],
      );
      expect(violations, isEmpty);
      expect(
        ZorphyPatchWire.listValue<int>(7, '/items', violations, _decodeInt),
        isNull,
      );
      expect(violations.last.expected, 'List<int>');
      violations.clear();
      expect(
        ZorphyPatchWire.listValue<int>(
          const [1, 'bad'],
          '/items',
          violations,
          _decodeInt,
        ),
        isNull,
      );
      expect(violations.single.path, '/items/1');
    });

    test('mapValue decodes entries, escapes pointers, and fails closed', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapValue<String, int>(
          const {'a/b': 1, 'c': 2},
          '/map',
          violations,
          decodeKey: ZorphyPatchWire.stringKey,
          decodeValue: _decodeInt,
        ),
        {'a/b': 1, 'c': 2},
      );
      expect(violations, isEmpty);
      expect(
        ZorphyPatchWire.mapValue<String, int>(
          7,
          '/map',
          violations,
          decodeKey: ZorphyPatchWire.stringKey,
          decodeValue: _decodeInt,
        ),
        isNull,
      );
      expect(violations.last.expected, 'Map<String, int>');
      violations.clear();
      expect(
        ZorphyPatchWire.mapValue<String, int>(
          const {'a/b': 'bad'},
          '/map',
          violations,
          decodeKey: ZorphyPatchWire.stringKey,
          decodeValue: _decodeInt,
        ),
        isNull,
      );
      expect(violations.single.path, '/map/a~1b');
    });
  });

  group('mapDelta', () {
    test('raw maps become replaceAll and list steps decode in order', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapDelta<String, int>(
          const {'a': 1},
          '/map',
          violations,
          decodeKey: ZorphyPatchWire.stringKey,
          decodeValue: _decodeInt,
        )!.apply(const {}),
        {'a': 1},
      );
      final replacement = ZorphyPatchWire.mapDelta<String, int>(
        const [
          {
            'op': 'replaceAll',
            'entries': {'a': 1},
          },
        ],
        '/map',
        violations,
        decodeKey: ZorphyPatchWire.stringKey,
        decodeValue: _decodeInt,
      );
      expect(violations, isEmpty);
      expect(replacement!.apply(const {'z': 9}), {'a': 1});
      final delta = ZorphyPatchWire.mapDelta<String, int>(
        const [
          {
            'op': 'replaceAll',
            'entries': {'a': 1},
          },
          {'op': 'put', 'key': 'b', 'value': 2},
          {'op': 'remove', 'key': 'a'},
        ],
        '/map',
        violations,
        decodeKey: ZorphyPatchWire.stringKey,
        decodeValue: _decodeInt,
      );
      expect(violations, isEmpty);
      expect(delta!.apply(const {'z': 9}), {'b': 2});
    });

    test('nullable map values survive put and raw replacement', () {
      final violations = <FieldViolation>[];
      final delta = ZorphyPatchWire.mapDelta<String, String?>(
        const [
          {'op': 'put', 'key': 'a', 'value': null},
        ],
        '/map',
        violations,
        decodeKey: ZorphyPatchWire.stringKey,
        decodeValue: _decodeNullableString,
      );
      expect(violations, isEmpty);
      expect(delta!.apply(const {}), {'a': null});
    });

    test('rejects malformed containers, steps, members, keys, and values', () {
      final cases = <Object?>[
        7,
        [7],
        [
          {'op': 'replaceAll'},
        ],
        [
          {'op': 'replaceAll', 'entries': 7},
        ],
        [
          {'op': 'put', 'key': 'a'},
        ],
        [
          {'op': 'put', 'value': 1},
        ],
        [
          {'op': 'put', 'key': 7, 'value': 1},
        ],
        [
          {'op': 'put', 'key': 'a', 'value': 'bad'},
        ],
        [
          {'op': 'remove'},
        ],
        [
          {'op': 'remove', 'key': 7},
        ],
        [
          {'op': 'bogus'},
        ],
        {'a': 'bad'},
      ];
      for (final raw in cases) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.mapDelta<String, int>(
            raw,
            '/map',
            violations,
            decodeKey: ZorphyPatchWire.stringKey,
            decodeValue: _decodeInt,
          ),
          isNull,
          reason: '$raw must fail closed',
        );
        expect(violations, isNotEmpty, reason: '$raw must name a violation');
      }
    });

    test('reports exact map operation violation paths and missing members', () {
      final cases = <(Object?, String)>[
        ({'a': 'bad'}, '/map/a'),
        ([7], '/map/0'),
        (
          [
            {'op': 'replaceAll', 'entries': 7},
          ],
          '/map/0/entries',
        ),
        (
          [
            {
              'op': 'replaceAll',
              'entries': {'a/b': 'bad'},
            },
          ],
          '/map/0/entries/a~1b',
        ),
        (
          [
            {'op': 'put', 'key': 'a'},
          ],
          '/map/0/value',
        ),
        (
          [
            {'op': 'put', 'value': 1},
          ],
          '/map/0/key',
        ),
        (
          [
            {'op': 'put', 'key': 7, 'value': 1},
          ],
          '/map/0/key',
        ),
        (
          [
            {'op': 'put', 'key': 'a', 'value': 'bad'},
          ],
          '/map/0/value',
        ),
        (
          [
            {'op': 'remove', 'key': 7},
          ],
          '/map/0/key',
        ),
        (
          [
            {'op': 'bogus'},
          ],
          '/map/0',
        ),
      ];
      for (final (raw, path) in cases) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.mapDelta<String, int>(
            raw,
            '/map',
            violations,
            decodeKey: ZorphyPatchWire.stringKey,
            decodeValue: _decodeInt,
          ),
          isNull,
        );
        expect(violations.single.path, path, reason: '$raw');
        if (raw is List && raw.length == 1 && raw.single is Map) {
          final op = raw.single as Map;
          if (op['op'] == 'put' && !op.containsKey('value')) {
            expect(violations.single.actual, 'missing');
          }
          if (op['op'] == 'put' && !op.containsKey('key')) {
            expect(violations.single.actual, 'missing');
          }
        }
      }
    });

    test('stringKey is a typed String decoder', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.stringKey('key', '/k', violations), 'key');
      expect(violations, isEmpty);
      expect(ZorphyPatchWire.stringKey(7, '/k', violations), isNull);
      expect(violations.single.expected, 'String');
    });
  });
}

enum _Status { active, paused }

int? _decodeInt(Object? value, String path, List<FieldViolation> violations) =>
    ZorphyPatchWire.as<int>(value, path, violations);

String? _decodeNullableString(
  Object? value,
  String path,
  List<FieldViolation> violations,
) => value == null ? null : ZorphyPatchWire.as<String>(value, path, violations);
