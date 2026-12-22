import 'package:test/test.dart';
import 'package:zorphy/src/cli/utils/field_parser.dart';

void main() {
  group('parseFieldList', () {
    test('splits a plain comma-separated list', () {
      expect(parseFieldList('a:int,b:String'), ['a:int', 'b:String']);
    });

    test('trims entries and drops empties', () {
      expect(parseFieldList(' a:int , , b:String ,'), ['a:int', 'b:String']);
    });

    test('a single field is returned whole', () {
      expect(parseFieldList('id:String'), ['id:String']);
    });

    test('keeps commas nested in a generic type argument', () {
      expect(parseFieldList('map:Map<String, int>,x:int'), [
        'map:Map<String, int>',
        'x:int',
      ]);
    });

    test('keeps commas nested in a nested generic', () {
      expect(parseFieldList('m:Map<String, List<int>>,y:bool'), [
        'm:Map<String, List<int>>',
        'y:bool',
      ]);
    });

    test('parses a positional record type as one field', () {
      expect(parseFieldList('coords:(double, double)'), [
        'coords:(double, double)',
      ]);
    });

    test('parses a named record type as one field', () {
      expect(parseFieldList('point:({double x, double y})'), [
        'point:({double x, double y})',
      ]);
    });

    test('parses a function type with comma-separated parameters', () {
      expect(parseFieldList('cb:void Function(int, String),n:int'), [
        'cb:void Function(int, String)',
        'n:int',
      ]);
    });

    test('parses a record nested inside a generic', () {
      expect(parseFieldList('pairs:List<(int, String)>,ok:bool'), [
        'pairs:List<(int, String)>',
        'ok:bool',
      ]);
    });

    test('reports an unmatched opening angle bracket', () {
      expect(
        () => parseFieldList('a:List<int'),
        throwsA(
          isA<FieldListFormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('List<int'), contains('<')),
          ),
        ),
      );
    });

    test('reports an unmatched opening parenthesis', () {
      expect(
        () => parseFieldList('a:(int, int'),
        throwsA(isA<FieldListFormatException>()),
      );
    });

    test('reports an unmatched closing bracket', () {
      expect(
        () => parseFieldList('a:int>,b:int'),
        throwsA(
          isA<FieldListFormatException>().having(
            (e) => e.message,
            'message',
            contains('>'),
          ),
        ),
      );
    });

    test('reports a mismatched closing delimiter', () {
      expect(
        () => parseFieldList('a:List<int)'),
        throwsA(
          isA<FieldListFormatException>().having(
            (e) => e.message,
            'message',
            contains(')'),
          ),
        ),
      );
    });

    test('reports an unmatched closing brace', () {
      expect(
        () => parseFieldList('a:})'),
        throwsA(isA<FieldListFormatException>()),
      );
    });
  });

  group('FieldListFormatException', () {
    test('toString names the exception and its message', () {
      const error = FieldListFormatException('unmatched "("');
      expect(error.toString(), 'FieldListFormatException: unmatched "("');
    });
  });
}
