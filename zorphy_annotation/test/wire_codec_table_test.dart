// Paired test for zorphy_annotation/lib/src/wire_codec_table.dart
// (arrrrny/zorphy#1187): the pure-Dart typed wire codec table contract.

import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

final class _Cat {
  final String name;
  const _Cat(this.name);

  @override
  bool operator ==(Object other) => other is _Cat && other.name == name;

  @override
  int get hashCode => name.hashCode;
}

final class _Dog {
  final int age;
  const _Dog(this.age);

  @override
  bool operator ==(Object other) => other is _Dog && other.age == age;

  @override
  int get hashCode => age.hashCode;
}

/// A throwable whose own [toString] throws: the diagnostic renderer must
/// contain that failure instead of letting it escape the catch (PR #1639
/// review finding on `zorphy_annotation/lib/src/wire_codec_table.dart`).
final class _ThrowingToString {
  @override
  String toString() => throw StateError('toString boom');
}

ZorphyWireCodecEntry<Object?> _catEntry() => ZorphyWireCodecEntry<Object?>(
  typeName: 'cat',
  matches: (value) => value is _Cat,
  encode: (value) => <String, Object?>{'name': (value as _Cat).name},
  decode: (wire) => _Cat(wire['name']! as String),
);

ZorphyWireCodecEntry<Object?> _dogEntry() => ZorphyWireCodecEntry<Object?>(
  typeName: 'dog',
  matches: (value) => value is _Dog,
  encode: (value) => <String, Object?>{'age': (value as _Dog).age},
  decode: (wire) => _Dog(wire['age']! as int),
);

void main() {
  group('ZorphyWireCodecTable', () {
    late ZorphyWireCodecTable<Object?> table;

    setUp(() {
      table = ZorphyWireCodecTable<Object?>([_catEntry(), _dogEntry()]);
    });

    test('typeNames lists every registered entry in declaration order', () {
      expect(table.typeNames, ['cat', 'dog']);
    });

    test('entryFor resolves a registered name and rejects an unknown one', () {
      expect(table.entryFor('cat')?.typeName, 'cat');
      expect(table.entryFor('wolf'), isNull);
    });

    test('typeNameOf maps a registered value to its stable type name', () {
      expect(table.typeNameOf(const _Cat('Tom')), 'cat');
      expect(table.typeNameOf(const _Dog(3)), 'dog');
    });

    test('round-trips every registered value through its wire form', () {
      final values = <Object?>[const _Cat('Tom'), const _Dog(3)];
      for (final value in values) {
        final typeName = table.typeNameOf(value);
        expect(typeName, isNotNull);
        final wire = table.encodeWire(value);
        expect(wire, isNotNull);
        expect(table.decodeWire(typeName!, wire!), value);
      }
    });

    test('unknown type names and unregistered values fail closed to null', () {
      expect(table.decodeWire('wolf', const <String, Object?>{}), isNull);
      expect(table.typeNameOf('not a registered value'), isNull);
      expect(table.encodeWire('not a registered value'), isNull);
      expect(table.typeNameOf(null), isNull);
      expect(table.encodeWire(null), isNull);
    });

    test('a malformed wire for a known type decodes to null', () {
      expect(table.decodeWire('cat', const <String, Object?>{}), isNull);
    });

    test('a match outside the table type fails closed instead of throwing', () {
      // A hand-written predicate can accept a value the table's Base cannot
      // encode: matches says yes, the encode parameter type says no. The
      // documented total contract means encodeWire answers null here, never
      // a TypeError from the cast.
      final loose = ZorphyWireCodecTable<_Dog>([
        ZorphyWireCodecEntry<_Dog>(
          typeName: 'loose',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{'age': value.age},
          decode: (wire) => null,
        ),
      ]);
      expect(loose.typeNameOf(const _Cat('Tom')), 'loose');
      expect(loose.encodeWire(const _Cat('Tom')), isNull);
    });

    test('an empty table answers null for everything', () {
      final empty = ZorphyWireCodecTable<Object?>(const []);
      expect(empty.typeNames, isEmpty);
      expect(empty.typeNameOf(const _Cat('Tom')), isNull);
      expect(empty.encodeWire(const _Cat('Tom')), isNull);
      expect(empty.decodeWire('cat', const <String, Object?>{}), isNull);
    });

    test('a duplicate typeName is rejected instead of silently last-wins (issue #1462)', () {
      expect(
        () => ZorphyWireCodecTable<Object?>([
          ZorphyWireCodecEntry<Object?>(
            typeName: 'dup',
            matches: (_) => true,
            encode: (Object? v) => <String, Object?>{},
            decode: (Map<String, Object?> w) => null,
          ),
          ZorphyWireCodecEntry<Object?>(
            typeName: 'dup',
            matches: (_) => true,
            encode: (Object? v) => <String, Object?>{},
            decode: (Map<String, Object?> w) => null,
          ),
        ]),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('#1451 item 6 — violation-preserving decode + mode/maxDepth', () {
    test(
      'decodeWireResult preserves violations and forwards mode/maxDepth',
      () {
        ZorphyWireMode? seenMode;
        int? seenMaxDepth;
        final strictEntry = ZorphyWireCodecEntry<Object?>(
          typeName: 'strict',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{'name': (value as _Cat).name},
          decode: (wire) => _Cat(wire['name']! as String),
          mode: ZorphyWireMode.tolerant,
          maxDepth: 32,
          decodeResult: (wire, {ZorphyWireMode? mode, int? maxDepth}) {
            seenMode = mode;
            seenMaxDepth = maxDepth;
            final name = wire['name'];
            if (name is String) return BoundaryOk<Object?>(_Cat(name));
            return const BoundaryErr<Object?>(
              targetType: 'strict',
              violations: <FieldViolation>[
                FieldViolation(
                  path: 'name',
                  expected: 'String',
                  actual: 'int',
                  code: 'typeMismatch',
                ),
              ],
            );
          },
        );
        final table = ZorphyWireCodecTable<Object?>([strictEntry]);

        final result = table.decodeWireResult(
          'strict',
          {'name': 7},
          mode: ZorphyWireMode.strict,
          maxDepth: 99,
        );
        expect(result, isA<BoundaryErr<Object?>>());
        final err = result as BoundaryErr<Object?>;
        expect(err.violations, hasLength(1));
        expect(err.violations.single.code, 'typeMismatch');
        // The caller's override wins over the entry default; the violation list
        // is preserved (not collapsed to null).
        expect(seenMode, ZorphyWireMode.strict);
        expect(seenMaxDepth, 99);

        // The value-only decodeWire still answers null on rejection and returns
        // the decoded value for a good wire (backwards compatible).
        expect(table.decodeWire('strict', {'name': 7}), isNull);
        expect(table.decodeWire('strict', {'name': 'ok'}), isA<_Cat>());
      },
    );

    test(
      'an entry without decodeResult falls back to the value-only decode',
      () {
        final table = ZorphyWireCodecTable<Object?>([_catEntry()]);
        final ok = table.decodeWireResult('cat', {'name': 'Tom'});
        expect(ok, isA<BoundaryOk<Object?>>());
        expect((ok as BoundaryOk<Object?>).value, isA<_Cat>());
        final bad = table.decodeWireResult('cat', const <String, Object?>{});
        expect(bad, isA<BoundaryErr<Object?>>());
        expect(table.decodeWire('cat', const <String, Object?>{}), isNull);
      },
    );

    test('an unknown type name is a BoundaryErr, not a throw', () {
      final table = ZorphyWireCodecTable<Object?>([_catEntry()]);
      final result = table.decodeWireResult('wolf', const <String, Object?>{});
      expect(result, isA<BoundaryErr<Object?>>());
      final err = result as BoundaryErr<Object?>;
      expect(err.targetType, 'wolf');
      expect(err.violations.single.path, '');
    });

    test('map-level decode failures use the empty root pointer', () {
      final table = ZorphyWireCodecTable<Object?>([_catEntry()]);
      final rejected = table.decodeWireResult(
        'cat',
        const <String, Object?>{},
      ) as BoundaryErr<Object?>;
      expect(rejected.targetType, 'cat');
      expect(rejected.violations.single.path, '');

      final throwing = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'boom',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => throw StateError('boom'),
        ),
      ]);
      final threw = throwing.decodeWireResult(
        'boom',
        const <String, Object?>{},
      ) as BoundaryErr<Object?>;
      expect(threw.targetType, 'boom');
      expect(threw.violations.single.path, '');
    });
  });

  group('#1572 — decodeWireResult surfaces the decoder diagnostic, never silent (AC1)', () {
    test(
      'an Exception from a value-only decode carries its type and message',
      () {
        final table = ZorphyWireCodecTable<Object?>([
          ZorphyWireCodecEntry<Object?>(
            typeName: 'boom',
            matches: (value) => value is _Cat,
            encode: (value) => <String, Object?>{},
            decode: (wire) => throw Exception('bad payload'),
          ),
        ]);
        final result = table.decodeWireResult(
          'boom',
          const <String, Object?>{},
        );
        expect(result, isA<BoundaryErr<Object?>>());
        final err = result as BoundaryErr<Object?>;
        expect(err.violations.single.actual, contains('Exception'));
        expect(err.violations.single.actual, contains('bad payload'));
      },
    );

    test('an Exception from decodeResult carries its type and message', () {
      final table = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'boom',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => null,
          decodeResult: (wire, {ZorphyWireMode? mode, int? maxDepth}) {
            throw Exception('result boom');
          },
        ),
      ]);
      final result = table.decodeWireResult('boom', const <String, Object?>{});
      expect(result, isA<BoundaryErr<Object?>>());
      final err = result as BoundaryErr<Object?>;
      expect(err.violations.single.actual, contains('Exception'));
      expect(err.violations.single.actual, contains('result boom'));
    });

    test('an Error from a value-only decode is captured with its type and message, not swallowed silently (AC1)', () {
      // Errors are programmer errors (e.g. a TypeError from a malformed wire),
      // but the table stays total and fail-closed: the throwable is captured
      // with its runtimeType + message, never the generic 'decoder threw'.
      final table = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'boom',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => throw StateError('programmer bug'),
        ),
      ]);
      final result = table.decodeWireResult('boom', const <String, Object?>{});
      expect(result, isA<BoundaryErr<Object?>>());
      final err = result as BoundaryErr<Object?>;
      expect(err.violations.single.actual, contains('StateError'));
      expect(err.violations.single.actual, contains('programmer bug'));
    });

    test(
      'an Error from decodeResult is captured with its type and message (AC1)',
      () {
        final table = ZorphyWireCodecTable<Object?>([
          ZorphyWireCodecEntry<Object?>(
            typeName: 'boom',
            matches: (value) => value is _Cat,
            encode: (value) => <String, Object?>{},
            decode: (wire) => null,
            decodeResult: (wire, {ZorphyWireMode? mode, int? maxDepth}) {
              throw StateError('result bug');
            },
          ),
        ]);
        final result = table.decodeWireResult(
          'boom',
          const <String, Object?>{},
        );
        expect(result, isA<BoundaryErr<Object?>>());
        final err = result as BoundaryErr<Object?>;
        expect(err.violations.single.actual, contains('StateError'));
        expect(err.violations.single.actual, contains('result bug'));
      },
    );

    test(
      'a pathological decoder message is clipped in the diagnostic (AC1)',
      () {
        final pathological = 'x' * 300;
        final table = ZorphyWireCodecTable<Object?>([
          ZorphyWireCodecEntry<Object?>(
            typeName: 'boom',
            matches: (value) => value is _Cat,
            encode: (value) => <String, Object?>{},
            decode: (wire) => throw Exception(pathological),
          ),
        ]);
        final result = table.decodeWireResult(
          'boom',
          const <String, Object?>{},
        );
        expect(result, isA<BoundaryErr<Object?>>());
        final actual =
            (result as BoundaryErr<Object?>).violations.single.actual;
        expect(actual, contains('Exception'));
        // Clipped to the 200-char budget + the ellipsis marker, not the full 300-char message.
        expect(actual.length, 201);
        expect(actual.endsWith('…'), isTrue);
        expect(actual.contains('Exception: '), isTrue);
        expect(actual.contains(pathological.substring(0, 100)), isTrue);
      },
    );

    test('negative control: a good wire decodes and a null-returning decoder still reports rejected', () {
      final good = ZorphyWireCodecTable<Object?>([_catEntry()]);
      expect(
        good.decodeWireResult('cat', {'name': 'Tom'}),
        isA<BoundaryOk<Object?>>(),
      );
      final nullReturning = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'nullish',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => null,
        ),
      ]);
      final rejected = nullReturning.decodeWireResult(
        'nullish',
        const <String, Object?>{},
      ) as BoundaryErr<Object?>;
      expect(rejected.violations.single.actual, 'rejected');
    });

    test('a throwable whose toString() throws is contained: BoundaryErr with the fallback, never a throw (AC1 hardening)', () {
      final table = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'boom',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => throw _ThrowingToString(),
        ),
      ]);
      // Never throws out of decodeWireResult: the diagnostic render failure
      // is contained and the bounded fallback is reported. The literal pins
      // the fallback (mutation scope: the fallback string is a changed
      // literal that must be test-killed, AGENTS.md rule 4.4).
      final result = table.decodeWireResult('boom', const <String, Object?>{});
      expect(result, isA<BoundaryErr<Object?>>());
      expect(
        (result as BoundaryErr<Object?>).violations.single.actual,
        'decoder threw',
      );
    });

    test('a throwable whose toString() throws is contained on the decodeResult path too (AC1 hardening)', () {
      final table = ZorphyWireCodecTable<Object?>([
        ZorphyWireCodecEntry<Object?>(
          typeName: 'boom',
          matches: (value) => value is _Cat,
          encode: (value) => <String, Object?>{},
          decode: (wire) => null,
          decodeResult: (wire, {ZorphyWireMode? mode, int? maxDepth}) {
            throw _ThrowingToString();
          },
        ),
      ]);
      final result = table.decodeWireResult('boom', const <String, Object?>{});
      expect(result, isA<BoundaryErr<Object?>>());
      expect(
        (result as BoundaryErr<Object?>).violations.single.actual,
        'decoder threw',
      );
    });
  });
}
