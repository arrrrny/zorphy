// Paired test for zorphy_annotation/lib/src/patch_wire/wire_value.dart:
// the _enumByName value coercion with an unknownValue fallback (issue #1275).

import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

enum _Status { open, closed, unknown }

int? _decodeInt(Object? value, String path, List<FieldViolation> violations) =>
    ZorphyPatchWire.as<int>(value, path, violations);

int? _decodeNullableInt(
  Object? value,
  String path,
  List<FieldViolation> violations,
) => ZorphyPatchWire.as<int>(value, path, violations, nullable: true);

String? _decodeStringKey(
  Object? value,
  String path,
  List<FieldViolation> violations,
) => ZorphyPatchWire.stringKey(value, path, violations);

void main() {
  test('unknownValue applies to a String wire name in tolerant mode only', () {
    final tolerant = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        'archived',
        '/status',
        tolerant,
        unknownValue: _Status.unknown,
      ),
      _Status.unknown,
    );
    expect(tolerant, isEmpty);

    final strict = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        'archived',
        '/status',
        strict,
        unknownValue: _Status.unknown,
        mode: ZorphyWireMode.strict,
      ),
      isNull,
    );
    expect(strict, hasLength(1));
  });

  test('an in-process enum value of the right type wins over fallback', () {
    final violations = <FieldViolation>[];
    expect(
      ZorphyPatchWire.enumByName(
        _Status.values,
        _Status.closed,
        '/status',
        violations,
        unknownValue: _Status.unknown,
      ),
      _Status.closed,
    );
    expect(violations, isEmpty);
  });

  group('ZorphyPatchWire.describe', () {
    test('describes null and wraps a value with its runtime type', () {
      expect(ZorphyPatchWire.describe(null), 'null');
      expect(ZorphyPatchWire.describe('x'), 'String ("x")');
      expect(ZorphyPatchWire.describe(5), 'int ("5")');
    });

    test('clips values longer than 60 characters', () {
      final long = List.filled(70, 'a').join();
      final clipped = List.filled(60, 'a').join();
      expect(ZorphyPatchWire.describe(long), 'String ("$clipped…")');
    });
  });

  group('ZorphyPatchWire.as', () {
    test('accepts a matching value and reports a wrong type', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.as<String>('ok', '/p', violations), 'ok');
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.as<String>(5, '/p', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/p');
      expect(violations.single.expected, 'String');
      expect(violations.single.actual, 'int ("5")');
    });

    test('rejects null unless nullable and records a violation', () {
      final strict = <FieldViolation>[];
      expect(ZorphyPatchWire.as<String>(null, '/p', strict), isNull);
      expect(strict, hasLength(1));
      expect(strict.single.path, '/p');
      expect(strict.single.expected, 'String');
      expect(strict.single.actual, 'null');

      final nullable = <FieldViolation>[];
      expect(
        ZorphyPatchWire.as<String>(null, '/p', nullable, nullable: true),
        isNull,
      );
      expect(nullable, isEmpty);
    });
  });

  group('ZorphyPatchWire.asNum and asDouble', () {
    test('asNum preserves ints and reports non-numeric values', () {
      final violations = <FieldViolation>[];
      final number = ZorphyPatchWire.asNum(7, '/n', violations);
      expect(number, isA<int>());
      expect(number, 7);
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.asNum('x', '/n', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/n');
      expect(violations.single.expected, 'num');
      expect(violations.single.actual, 'String ("x")');
    });

    test('asDouble widens ints and reports non-numeric values', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.asDouble(2, '/d', violations), 2.0);
      expect(ZorphyPatchWire.asDouble(1.5, '/d', violations), 1.5);
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.asDouble('x', '/d', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/d');
      expect(violations.single.expected, 'double');
      expect(violations.single.actual, 'String ("x")');
    });
  });

  group('ZorphyPatchWire.asDateTime', () {
    test('accepts a DateTime and a valid ISO-8601 string', () {
      final violations = <FieldViolation>[];
      final instant = DateTime.utc(2024, 2, 29, 12, 30, 45);
      expect(ZorphyPatchWire.asDateTime(instant, '/t', violations), instant);
      expect(
        ZorphyPatchWire.asDateTime(
          '2024-02-29T12:30:45.000Z',
          '/t',
          violations,
        ),
        instant,
      );
      expect(
        ZorphyPatchWire.asDateTime('2021-03-31T23:59:59', '/t', violations),
        DateTime(2021, 3, 31, 23, 59, 59),
      );
      expect(violations, isEmpty);
    });

    test('rejects out-of-range calendar components and bad values', () {
      for (final bad in <Object?>[
        '2021-02-29T00:00:00.000Z',
        '2020-01-42T00:00:00.000Z',
        '2020-13-01T00:00:00.000Z',
        '2020-00-10T00:00:00.000Z',
        '2020-01-00T00:00:00.000Z',
        '2020-01-01T24:00:00.000Z',
        '2020-01-01T00:60:00.000Z',
        '2020-01-01T00:00:60.000Z',
        'not-a-date',
        5,
      ]) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.asDateTime(bad, '/t', violations),
          isNull,
          reason: 'must reject $bad',
        );
        expect(violations, hasLength(1), reason: 'must report $bad');
        expect(violations.single.path, '/t');
        expect(violations.single.expected, 'DateTime (ISO-8601 String)');
      }
      final typed = <FieldViolation>[];
      ZorphyPatchWire.asDateTime(5, '/t', typed);
      expect(typed.single.actual, 'int ("5")');
    });
  });

  group('ZorphyPatchWire.asDuration', () {
    test('accepts a Duration and a microseconds int; rejects others', () {
      final violations = <FieldViolation>[];
      const duration = Duration(microseconds: 123);
      expect(
        ZorphyPatchWire.asDuration(duration, '/d', violations),
        same(duration),
      );
      expect(ZorphyPatchWire.asDuration(123, '/d', violations), duration);
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.asDuration('x', '/d', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/d');
      expect(violations.single.expected, 'Duration (microseconds int)');
      expect(violations.single.actual, 'String ("x")');

      final fractional = <FieldViolation>[];
      expect(ZorphyPatchWire.asDuration(1.5, '/d', fractional), isNull);
      expect(fractional.single.actual, 'double ("1.5")');
    });
  });

  group('ZorphyPatchWire.asUri', () {
    test('accepts a Uri and a parseable string; rejects invalid values', () {
      final violations = <FieldViolation>[];
      final uri = Uri.parse('https://example.com/a?b=1');
      expect(ZorphyPatchWire.asUri(uri, '/u', violations), same(uri));
      expect(
        ZorphyPatchWire.asUri('https://example.com/a?b=1', '/u', violations),
        uri,
      );
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.asUri(5, '/u', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/u');
      expect(violations.single.expected, 'Uri (String)');
      expect(violations.single.actual, 'int ("5")');

      final invalid = <FieldViolation>[];
      expect(ZorphyPatchWire.asUri('http://[::1', '/u', invalid), isNull);
      expect(invalid, hasLength(1));
      expect(invalid.single.expected, 'Uri (String)');
    });
  });

  group('ZorphyPatchWire.asUint8List', () {
    test('accepts bytes, int lists and base64 strings', () {
      final violations = <FieldViolation>[];
      final bytes = Uint8List.fromList(<int>[1, 2, 3]);
      expect(ZorphyPatchWire.asUint8List(bytes, '/b', violations), same(bytes));
      expect(
        ZorphyPatchWire.asUint8List(<int>[4, 5], '/b', violations),
        orderedEquals(<int>[4, 5]),
      );
      expect(
        ZorphyPatchWire.asUint8List(
          base64Encode(<int>[6, 7]),
          '/b',
          violations,
        ),
        orderedEquals(<int>[6, 7]),
      );
      expect(violations, isEmpty);

      expect(ZorphyPatchWire.asUint8List('!!!', '/b', violations), isNull);
      expect(violations, hasLength(1));
      expect(violations.single.path, '/b');
      expect(violations.single.expected, 'Uint8List (base64 String)');
      expect(violations.single.actual, 'String ("!!!")');

      expect(ZorphyPatchWire.asUint8List(5, '/b', violations), isNull);
      expect(violations, hasLength(2));
      expect(violations.last.actual, 'int ("5")');
    });

    test('rejects out-of-range int elements with a FieldViolation', () {
      // #1561: Uint8List.fromList masks with & 0xFF, so [-1, 300] used to
      // decode as [255, 44] with zero violations. Every out-of-range element
      // must reject the whole value with one violation instead.
      for (final bad in <List<int>>[
        <int>[-1],
        <int>[256],
        <int>[-1, 300],
        <int>[1, -1, 2],
        <int>[0, 256, 2],
      ]) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.asUint8List(bad, '/b', violations),
          isNull,
          reason: '$bad must not be silently masked',
        );
        expect(violations, hasLength(1), reason: '$bad');
        expect(violations.single.path, '/b');
        expect(violations.single.expected, 'Uint8List (List<int> bytes 0-255)');
        expect(violations.single.actual, 'List<int> ("$bad")');
      }
    });

    test('accepts byte-boundary int lists without a violation', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.asUint8List(<int>[0, 127, 255], '/b', violations),
        orderedEquals(<int>[0, 127, 255]),
      );
      expect(violations, isEmpty);
    });

    test('accepts an empty int list as empty bytes', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.asUint8List(<int>[], '/b', violations), isEmpty);
      expect(violations, isEmpty);
    });
  });

  group('ZorphyPatchWire.mapKey', () {
    test('parses every supported key type from its wire string', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.mapKey<int>(5, '/k', violations), 5);
      expect(ZorphyPatchWire.mapKey<int>('42', '/k', violations), 42);
      expect(ZorphyPatchWire.mapKey<double>('1.5', '/k', violations), 1.5);
      expect(ZorphyPatchWire.mapKey<num>('7', '/k', violations), 7);
      expect(ZorphyPatchWire.mapKey<bool>('true', '/k', violations), isTrue);
      expect(ZorphyPatchWire.mapKey<bool>('false', '/k', violations), isFalse);
      expect(
        ZorphyPatchWire.mapKey<Duration>('9', '/k', violations),
        const Duration(microseconds: 9),
      );
      expect(
        ZorphyPatchWire.mapKey<Uri>('https://a.example/x', '/k', violations),
        Uri.parse('https://a.example/x'),
      );
      expect(
        ZorphyPatchWire.mapKey<DateTime>(
          '2024-01-02T03:04:05.000Z',
          '/k',
          violations,
        ),
        DateTime.utc(2024, 1, 2, 3, 4, 5),
      );
      expect(
        ZorphyPatchWire.mapKey<_Status>(
          'closed',
          '/k',
          violations,
          enumValues: _Status.values,
        ),
        _Status.closed,
      );
      expect(violations, isEmpty);
    });

    test('reports unparseable or unsupported keys', () {
      final violations = <FieldViolation>[];
      expect(ZorphyPatchWire.mapKey<int>('abc', '/k', violations), isNull);
      expect(ZorphyPatchWire.mapKey<int>('1.5', '/k', violations), isNull);
      expect(ZorphyPatchWire.mapKey<bool>('yes', '/k', violations), isNull);
      expect(ZorphyPatchWire.mapKey<Duration>('abc', '/k', violations), isNull);
      expect(
        ZorphyPatchWire.mapKey<Uri>('http://[::1', '/k', violations),
        isNull,
      );
      expect(
        ZorphyPatchWire.mapKey<DateTime>('not-a-date', '/k', violations),
        isNull,
      );
      expect(
        ZorphyPatchWire.mapKey<_Status>(
          'archived',
          '/k',
          violations,
          enumValues: _Status.values,
        ),
        isNull,
      );
      expect(violations, hasLength(7));
      for (final violation in violations) {
        expect(violation.path, '/k');
        expect(violation.expected, endsWith(' key'));
      }
      expect(violations.first.expected, 'int key');
      expect(violations.first.actual, 'String ("abc")');
    });
  });

  group('ZorphyPatchWire.mapKeyOf', () {
    test('spells every supported key type', () {
      expect(ZorphyPatchWire.mapKeyOf<String>('a/b'), 'a/b');
      expect(ZorphyPatchWire.mapKeyOf<_Status>(_Status.closed), 'closed');
      expect(
        ZorphyPatchWire.mapKeyOf<Duration>(const Duration(microseconds: 123)),
        '123',
      );
      expect(
        ZorphyPatchWire.mapKeyOf<Uri>(Uri.parse('https://a.example/x')),
        'https://a.example/x',
      );
      expect(
        ZorphyPatchWire.mapKeyOf<DateTime>(DateTime.utc(2024, 1, 2, 3, 4, 5)),
        '2024-01-02T03:04:05.000Z',
      );
      expect(ZorphyPatchWire.mapKeyOf<int>(7), '7');
      expect(ZorphyPatchWire.mapKeyOf<double>(1.5), '1.5');
      expect(ZorphyPatchWire.mapKeyOf<num>(2), '2');
      expect(ZorphyPatchWire.mapKeyOf<bool>(true), 'true');
      expect(ZorphyPatchWire.mapKeyOf<bool>(false), 'false');
    });

    test('refuses a key with no JSON round-trip', () {
      expect(
        () => ZorphyPatchWire.mapKeyOf<Object>(Object()),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('unsupported Map key type (no JSON round-trip)'),
          ),
        ),
      );
    });

    test('refuses a null key: it would collide with the string "null" on the wire (AC2)', () {
      // A JSON object key is always a String; a null key has no JSON spelling,
      // and the old `null -> 'null'` conflated it with the literal string key
      // "null", silently merging or dropping entries. Refuse it instead (#1572).
      expect(
        () => ZorphyPatchWire.mapKeyOf<String?>(null),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('null'),
          ),
        ),
      );
      expect(() => ZorphyPatchWire.mapKeyOf<int?>(null), throwsArgumentError);
      // The string "null" is a legitimate key and still spells normally.
      expect(ZorphyPatchWire.mapKeyOf<String?>('null'), 'null');
      expect(ZorphyPatchWire.mapKeyOf<String>('null'), 'null');
    });
  });

  group('ZorphyPatchWire.asObject', () {
    test('accepts a string-keyed map and reports other values', () {
      final violations = <FieldViolation>[];
      final ok = <String, Object?>{'a': 1};
      expect(ZorphyPatchWire.asObject(ok, '/o', violations), same(ok));
      expect(
        ZorphyPatchWire.asObject(
          <String, Object?>{'nested': <String, Object?>{}},
          '/o',
          violations,
        ),
        isA<Map<String, Object?>>(),
      );
      expect(violations, isEmpty);

      expect(
        ZorphyPatchWire.asObject(<Object?, Object?>{1: 'a'}, '/o', violations),
        isNull,
      );
      expect(violations, hasLength(1));
      expect(violations.single.path, '/o');
      expect(violations.single.expected, 'Map<String, Object?>');
      expect(violations.single.actual, contains('Map<Object?, Object?>'));
    });
  });

  group('ZorphyPatchWire.listValue', () {
    test('decodes every element and reports non-list values', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.listValue<int>(
          <Object?>[1, 2],
          '/l',
          violations,
          _decodeInt,
        ),
        <int>[1, 2],
      );
      expect(violations, isEmpty);

      expect(
        ZorphyPatchWire.listValue<int?>(
          <Object?>[null, 3],
          '/l',
          violations,
          _decodeNullableInt,
        ),
        <int?>[null, 3],
      );
      expect(violations, isEmpty);

      expect(
        ZorphyPatchWire.listValue<int>('x', '/l', violations, _decodeInt),
        isNull,
      );
      expect(violations, hasLength(1));
      expect(violations.single.path, '/l');
      expect(violations.single.expected, 'List<int>');
      expect(violations.single.actual, 'String ("x")');
    });

    test('an element failure nullifies the read and names its nested path', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.listValue<int>(
          <Object?>[1, 'x'],
          '/l',
          violations,
          _decodeInt,
        ),
        isNull,
      );
      expect(violations, hasLength(1));
      expect(violations.single.path, '/l/1');
      expect(violations.single.expected, 'int');
      expect(violations.single.actual, 'String ("x")');
    });
  });

  group('ZorphyPatchWire.mapValue', () {
    test('decodes every entry and reports non-map values', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapValue<String, int>(
          <Object?, Object?>{'a': 1, 'b': 2},
          '/m',
          violations,
          decodeKey: _decodeStringKey,
          decodeValue: _decodeInt,
        ),
        <String, int>{'a': 1, 'b': 2},
      );
      expect(violations, isEmpty);

      expect(
        ZorphyPatchWire.mapValue<String, int>(
          'x',
          '/m',
          violations,
          decodeKey: _decodeStringKey,
          decodeValue: _decodeInt,
        ),
        isNull,
      );
      expect(violations, hasLength(1));
      expect(violations.single.path, '/m');
      expect(violations.single.expected, 'Map<String, int>');
      expect(violations.single.actual, 'String ("x")');
    });

    test('an entry failure nullifies the read and names its pointer path', () {
      final violations = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapValue<String, int>(
          <Object?, Object?>{'a/b': 'x'},
          '/m',
          violations,
          decodeKey: _decodeStringKey,
          decodeValue: _decodeInt,
        ),
        isNull,
      );
      expect(violations, hasLength(1));
      expect(violations.single.path, '/m/a~1b');
      expect(violations.single.expected, 'int');
      expect(violations.single.actual, 'String ("x")');
    });
  });

  group('AC4 DateTime map keys enforce the ISO calendar (#1445)', () {
    test('an out-of-range calendar day in an extended date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '2020-01-42',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('an out-of-range day in a compact date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '20200142',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('an out-of-range month in a compact date is a violation', () {
      final violations = <FieldViolation>[];
      final key = ZorphyPatchWire.mapKey<DateTime>(
        '20201311',
        '/k',
        violations,
      );
      expect(key, isNull);
      expect(violations, isNotEmpty);
    });

    test('a valid extended and compact date key still parse (guards)', () {
      final extended = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapKey<DateTime>(
          '2020-01-11T00:00:00.000Z',
          '/k',
          extended,
        ),
        isNotNull,
      );
      expect(extended, isEmpty);

      final compact = <FieldViolation>[];
      expect(
        ZorphyPatchWire.mapKey<DateTime>('20200111', '/k', compact),
        isNotNull,
      );
      expect(compact, isEmpty);
    });
  });

  group('G13 compact+time and signed-year ISO calendar validation (#1560)', () {
    test(
      'an out-of-range day in compact+time is a violation, not normalized',
      () {
        for (final bad in <String>[
          '20200142T120000Z', // was accepted as 2020-02-11
          '20200142T240000Z', // hour 24 in compact+time
          '+002020-01-42', // signed year, day 42
          '+002020-01-32', // signed year, day 32
        ]) {
          final violations = <FieldViolation>[];
          expect(
            ZorphyPatchWire.asDateTime(bad, '/t', violations),
            isNull,
            reason: 'must reject $bad',
          );
          expect(violations, hasLength(1), reason: 'must report $bad');
          expect(violations.single.path, '/t');
          expect(violations.single.expected, 'DateTime (ISO-8601 String)');
        }
      },
    );

    test('an out-of-range timezone offset is a violation, not normalized', () {
      for (final bad in <String>[
        '2020-01-01T00:00:00+24:00',
        '2020-01-01T00:00:00+05:60',
        '2020-01-01T00:00:00+99:99',
        '2020-01-01T00:00:00.5+24:00',
      ]) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.asDateTime(bad, '/t', violations),
          isNull,
          reason: 'must reject $bad',
        );
        expect(violations, hasLength(1), reason: 'must report $bad');
      }
    });

    test(
      'valid compact+time and signed-year dates still parse (both paths)',
      () {
        expect(
          ZorphyPatchWire.asDateTime(
            '20200131T120000Z',
            '/t',
            <FieldViolation>[],
          ),
          DateTime.utc(2020, 1, 31, 12),
        );
        expect(
          ZorphyPatchWire.asDateTime('+002020-01-31', '/t', <FieldViolation>[]),
          DateTime(2020, 1, 31),
        );

        // The map-key path shares the guard (#1445).
        final key = <FieldViolation>[];
        expect(
          ZorphyPatchWire.mapKey<DateTime>('20200131T120000Z', '/k', key),
          DateTime.utc(2020, 1, 31, 12),
        );
        expect(key, isEmpty);
        final signed = <FieldViolation>[];
        expect(
          ZorphyPatchWire.mapKey<DateTime>('+002020-01-31', '/k', signed),
          DateTime(2020, 1, 31),
        );
        expect(signed, isEmpty);
        for (final bad in <String>['20200142T120000Z', '+002020-01-42']) {
          final v = <FieldViolation>[];
          expect(
            ZorphyPatchWire.mapKey<DateTime>(bad, '/k', v),
            isNull,
            reason: 'must reject key $bad',
          );
          expect(v, hasLength(1));
        }
      },
    );

    test('out-of-range extended components and offsets stay rejected', () {
      for (final bad in <String>[
        '2020-02-30T00:00:00Z',
        '2021-13-01T00:00:00Z',
        '2020-01-32T00:00:00Z',
        '2020-01-01T23:60:00Z',
        '2020-01-01T00:00:60Z',
        '2020-01-01T24:00:00Z',
        '2020-01-31T12:00:00+24:00',
        '2020-01-31T12:00:00+05:60',
      ]) {
        final violations = <FieldViolation>[];
        expect(
          ZorphyPatchWire.asDateTime(bad, '/t', violations),
          isNull,
          reason: 'must reject $bad',
        );
        expect(violations, hasLength(1), reason: 'must report $bad');
      }
    });
  });
}
