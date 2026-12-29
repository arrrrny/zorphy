import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/models/entity_config.dart` (test pairing
/// rule 9).
///
/// Covers the issue #1456 field-meta grammar (the `;`-separated
/// `@ZorphyField`/annotation tokens) and the `@ZorphyIndex.path` index form.
void main() {
  group('FieldDefinition.parse v3 meta (issue #1456)', () {
    test('parses a single json wire name', () {
      final f = FieldDefinition.parse('in_:String:json=in');
      expect(f.jsonName, 'in');
      expect(f.ignore, isFalse);
      expect(f.redacted, isFalse);
    });

    test('parses semicolon-separated flags incl. redacted/domainBool', () {
      final f = FieldDefinition.parse(
        'ssn:String:json=ssn;redacted;domainBool;includeInDigest=false',
      );
      expect(f.jsonName, 'ssn');
      expect(f.redacted, isTrue);
      expect(f.domainBool, isTrue);
      expect(f.includeInDigest, false);
      expect(f.ignore, isFalse);
    });

    test('parses ignore and the boolean flags', () {
      final f = FieldDefinition.parse('token:String:ignore;includeIfNull=true');
      expect(f.ignore, isTrue);
      expect(f.includeIfNull, true);
      expect(f.includeInDigest, isNull); // not set → emitter default
    });

    test('parses unknownEnumValue and mockExample as verbatim expressions', () {
      final f = FieldDefinition.parse(
        'status:Status:unknownEnumValue=Status.unknown;mockExample=42',
      );
      expect(f.unknownEnumValue, 'Status.unknown');
      expect(f.mockExample, '42');
      expect(f.mockPreset, isNull);
    });

    test('parses a mock preset', () {
      final f = FieldDefinition.parse('email:String:mock=email');
      expect(f.mockPreset, 'email');
      expect(f.mockExample, isNull);
    });

    test('a generic/record type keeps its commas and takes the meta', () {
      final f = FieldDefinition.parse(
        'lookup:Map<String, int>:json=lookup;redacted',
      );
      expect(f.type, 'Map<String, int>');
      expect(f.jsonName, 'lookup');
      expect(f.redacted, isTrue);
    });

    test('rejects an unknown meta token with a clear message', () {
      expect(
        () => FieldDefinition.parse('x:String:bogusFlag'),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('bogusFlag'),
          ),
        ),
      );
    });

    test('rejects a second json= wire name', () {
      expect(
        () => FieldDefinition.parse('x:String:json=a;json=b'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('rejects a non-boolean boolean flag', () {
      expect(
        () => FieldDefinition.parse('x:String:includeIfNull=maybe'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test(
      'rejects a bare comma inside a meta token (meta is semicolon-separated)',
      () {
        // Review of #1497: `json=a,b` was silently accepted as the wire name
        // 'a,b'. A bare comma in a token is a typo — split the --field list at
        // the CLI level instead.
        expect(
          () => FieldDefinition.parse('foo:String:json=a,b'),
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.message,
              'message',
              allOf(contains('comma'), contains('semicolon')),
            ),
          ),
        );
      },
    );

    test('preserves colons inside a mockExample URL / map literal', () {
      // Review of #1497: the full split() cut the URL/map into extra parts
      // and rejected the field before the mockExample branch ran.
      final url = FieldDefinition.parse(
        'url:String:mockExample="https://example.com"',
      );
      expect(url.mockExample, contains('https://example.com'));
      final map = FieldDefinition.parse('m:String:mockExample={"a":1,"b":2}');
      expect(map.mockExample, contains('{"a":1,"b":2}'));
    });

    test('hasZorphyFieldFlags / hasExtraAnnotations reflect the flags', () {
      expect(FieldDefinition.parse('a:String').hasZorphyFieldFlags, isFalse);
      expect(
        FieldDefinition.parse('a:String:ignore').hasZorphyFieldFlags,
        isTrue,
      );
      expect(
        FieldDefinition.parse('a:String:redacted').hasExtraAnnotations,
        isTrue,
      );
      expect(FieldDefinition.parse('a:String').hasExtraAnnotations, isFalse);
    });

    test('copyWith preserves the v3 flags', () {
      final f = FieldDefinition.parse(
        'a:String:redacted;includeInDigest=false',
      );
      final copy = f.copyWith(type: 'int', nullable: true);
      expect(copy.type, 'int');
      expect(copy.nullable, true);
      expect(copy.redacted, isTrue);
      expect(copy.includeInDigest, false);
      expect(copy.jsonName, isNull);
    });
  });

  group('IndexDefinition paths (issue #1456 / @ZorphyIndex.path)', () {
    test('parse still handles the symbol form with :unique', () {
      final i = IndexDefinition.parse('sellerId,sku:unique');
      expect(i.fields, ['sellerId', 'sku']);
      expect(i.unique, isTrue);
      expect(i.paths, isNull);
    });

    test('parsePaths builds a path index', () {
      final i = IndexDefinition.parsePaths('current.observedAtMillis');
      expect(i.paths, ['current.observedAtMillis']);
      expect(i.fields, isEmpty);
      expect(i.unique, isFalse);
    });

    test('parsePaths handles multiple paths and :unique', () {
      final i = IndexDefinition.parsePaths('a.b,c.d:unique');
      expect(i.paths, ['a.b', 'c.d']);
      expect(i.unique, isTrue);
    });

    test('parsePaths rejects an empty component', () {
      expect(
        () => IndexDefinition.parsePaths('a..b'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => IndexDefinition.parsePaths('.a'),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => IndexDefinition.parsePaths('a.'),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('the path index is not confused with the symbol form', () {
      final symbol = IndexDefinition.parse('x,y');
      final path = IndexDefinition.parsePaths('x.y');
      expect(symbol.paths, isNull);
      expect(path.fields, isEmpty);
      expect(path.paths, ['x.y']);
    });
  });

  group('EntityConfig.typeParams (issue #1503)', () {
    test('defaults to an empty list, keeping the config non-generic', () {
      const config = EntityConfig(name: 'Todo');
      expect(config.typeParams, isEmpty);
    });

    test('copyWith carries a type-parameter list and preserves the rest', () {
      final config = const EntityConfig(name: 'Todo')
          .copyWith(typeParams: const ['T', 'U']);
      expect(config.typeParams, ['T', 'U']);
      expect(config.name, 'Todo');
    });

    test('an explicit empty list equals the default (no generic surface)', () {
      const withEmpty = EntityConfig(name: 'Todo', typeParams: []);
      const plain = EntityConfig(name: 'Todo');
      expect(withEmpty.typeParams, plain.typeParams);
      expect(withEmpty.typeParams, isEmpty);
    });
  });
}
