import 'package:test/test.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

void main() {
  group('canonical JSON scalars', () {
    test('wraps the intent name and empty fields exactly', () {
      expect(
        ZorphyIntentDigest.canonicalJson('empty', {}),
        '{"fields":{},"intentName":"empty"}',
      );
    });

    test('emits null, booleans, integers, and doubles distinctly', () {
      expect(
        ZorphyIntentDigest.canonicalJson('types', {
          'null': null,
          'true': true,
          'false': false,
          'int': 2,
          'double': 2.0,
          'fraction': 2.5,
        }),
        '{"fields":{"double":2.0,"false":false,"fraction":2.5,"int":2,'
        '"null":null,"true":true},"intentName":"types"}',
      );
    });

    test('JSON-escapes strings and map keys', () {
      expect(
        ZorphyIntentDigest.canonicalJson('string', {'value': 'quote"\\\n'}),
        r'{"fields":{"value":"quote\"\\\n"},"intentName":"string"}',
      );
      expect(
        ZorphyIntentDigest.canonicalJson('key', {'a"b': 1}),
        r'{"fields":{"a\"b":1},"intentName":"key"}',
      );
    });

    test('keeps shortest round-trip double forms and folds signed zero', () {
      expect(
        ZorphyIntentDigest.canonicalJson('double', {'value': 1e21}),
        '{"fields":{"value":1e+21},"intentName":"double"}',
      );
      // #1197: -0.0 and 0.0 are the same double, so they share one canonical
      // form (and one digest) instead of splitting the identity in two.
      expect(
        ZorphyIntentDigest.canonicalJson('double', {'value': -0.0}),
        '{"fields":{"value":0.0},"intentName":"double"}',
      );
      expect(
        ZorphyIntentDigest.canonicalJson('double', {'value': -0.0}),
        ZorphyIntentDigest.canonicalJson('double', {'value': 0.0}),
      );
    });
  });

  group('canonical JSON collections', () {
    test('sorts map keys recursively and preserves list order', () {
      expect(
        ZorphyIntentDigest.canonicalJson('nested', {
          'z': [
            1,
            {'b': false, 'a': null},
          ],
          'a': {'y': 2.0, 'x': 'v'},
        }),
        '{"fields":{"a":{"x":"v","y":2.0},'
        '"z":[1,{"a":null,"b":false}]},"intentName":"nested"}',
      );
    });

    test('emits empty maps and lists structurally', () {
      expect(
        ZorphyIntentDigest.canonicalJson('collections', {
          'map': {},
          'list': [],
        }),
        '{"fields":{"list":[],"map":{}},"intentName":"collections"}',
      );
    });
  });

  group('canonical JSON rejection', () {
    test('rejects every non-finite double with the documented message', () {
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        expect(
          () => ZorphyIntentDigest.canonicalJson('number', {'value': value}),
          throwsA(
            isA<ArgumentError>().having(
              (error) => error.message,
              'message',
              'an intent field must be finite to have a canonical form',
            ),
          ),
        );
      }
    });

    test('rejects non-string nested map keys with their runtime type', () {
      expect(
        () => ZorphyIntentDigest.canonicalJson('key', {
          'payload': <Object, Object?>{1: 'a'},
        }),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message,
            'message',
            'an intent field map key must be a String, got int',
          ),
        ),
      );
    });

    test('rejects unsupported values with the JSON-encodable contract', () {
      for (final value in [
        <int>{1, 2},
        DateTime(2026),
        Object(),
      ]) {
        expect(
          () => ZorphyIntentDigest.canonicalJson('value', {'value': value}),
          throwsA(
            isA<ArgumentError>().having(
              (error) => error.message,
              'message',
              'an intent field must be JSON-encodable (null, bool, num, String, '
                  'Map<String, Object?>, or a List of those)',
            ),
          ),
        );
      }
    });
  });

  group('intent digest', () {
    test('matches a known SHA-256 vector and lowercase hex format', () {
      final digest = ZorphyIntentDigest.compute('inspect_product', {
        'productId': 'p-1',
      });

      expect(
        digest,
        '00305097be3712182dcfe3df4030d36336b8e6768d5cf8d545601371a3b44688',
      );
      expect(digest, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('is independent of map iteration order at every depth', () {
      expect(
        ZorphyIntentDigest.compute('x', {
          'b': [
            1,
            {'d': 4, 'c': 3},
          ],
          'a': 2,
        }),
        ZorphyIntentDigest.compute('x', {
          'a': 2,
          'b': [
            1,
            {'c': 3, 'd': 4},
          ],
        }),
      );
    });

    test(
      'separates intent names, field names, list order, and scalar types',
      () {
        expect(
          ZorphyIntentDigest.compute('a', {'b': 'c'}),
          isNot(ZorphyIntentDigest.compute('b', {'a': 'c'})),
        );
        expect(
          ZorphyIntentDigest.compute('x', {'a': 1}),
          isNot(ZorphyIntentDigest.compute('x', {'b': 1})),
        );
        expect(
          ZorphyIntentDigest.compute('x', {
            'items': [1, 2],
          }),
          isNot(
            ZorphyIntentDigest.compute('x', {
              'items': [2, 1],
            }),
          ),
        );
        expect(
          ZorphyIntentDigest.compute('x', {'value': 2}),
          isNot(ZorphyIntentDigest.compute('x', {'value': 2.0})),
        );
        expect(
          ZorphyIntentDigest.compute('x', {'value': true}),
          isNot(ZorphyIntentDigest.compute('x', {'value': 'true'})),
        );
        expect(
          ZorphyIntentDigest.compute('x', {'value': null}),
          isNot(ZorphyIntentDigest.compute('x', {})),
        );
      },
    );
  });
}
