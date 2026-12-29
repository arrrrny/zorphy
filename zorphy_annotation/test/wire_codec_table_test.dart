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
}
