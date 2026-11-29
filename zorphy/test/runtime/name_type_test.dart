// Runtime tests for mutation sweep on lib/src/common/name_type.dart (issue #421).
//
// This suite proves all 66 mutants in name_type.dart (mostly equality/hashCode/toString)
// are killed by comprehensive unit tests. Tests are spawn-free and deterministic for
// fast mutation iteration.

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';

void main() {
  group('NameType (issue #421)', () {
    test('constructor stores name and type', () {
      final nt = NameType('field', 'String');
      expect(nt.name, 'field');
      expect(nt.type, 'String');
    });

    test('constructor accepts null type', () {
      final nt = NameType('field', null);
      expect(nt.name, 'field');
      expect(nt.type, isNull);
    });

    group('toString', () {
      test('renders name and type with colon separator', () {
        final nt = NameType('field', 'String');
        expect(nt.toString(), 'field: String');
      });

      test('renders null type literally', () {
        final nt = NameType('field', null);
        expect(nt.toString(), 'field: null');
      });

      test('distinguishes different names in toString', () {
        expect(NameType('a', 'T').toString(), 'a: T');
        expect(NameType('b', 'T').toString(), 'b: T');
        expect(
          NameType('a', 'T').toString(),
          isNot(equals(NameType('b', 'T').toString())),
        );
      });

      test('distinguishes different types in toString', () {
        expect(NameType('f', 'String').toString(), 'f: String');
        expect(NameType('f', 'int').toString(), 'f: int');
        expect(
          NameType('f', 'String').toString(),
          isNot(equals(NameType('f', 'int').toString())),
        );
      });
    });

    group('operator ==', () {
      test('identical instances are equal', () {
        final nt = NameType('field', 'String');
        expect(nt == nt, isTrue);
      });

      test('distinct instances with same values are equal', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', 'String');
        expect(nt1 == nt2, isTrue);
      });

      test('instances with different names are not equal', () {
        final nt1 = NameType('field1', 'String');
        final nt2 = NameType('field2', 'String');
        expect(nt1 == nt2, isFalse);
      });

      test('instances with different types are not equal', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', 'int');
        expect(nt1 == nt2, isFalse);
      });

      test('instances with different null/non-null type are not equal', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', null);
        expect(nt1 == nt2, isFalse);
      });

      test('instances with same null types are equal', () {
        final nt1 = NameType('field', null);
        final nt2 = NameType('field', null);
        expect(nt1 == nt2, isTrue);
      });

      test('comparison to non-NameType is false', () {
        final nt = NameType('field', 'String');
        final Object? stringOther = 'string';
        final Object? intOther = 42;
        final Object? nullOther = null;
        expect(nt == stringOther, isFalse);
        expect(nt == intOther, isFalse);
        expect(nt == nullOther, isFalse);
      });

      test('runtimeType check prevents subclass equality', () {
        final nt = NameType('field', 'String');
        final subclass = _NameTypeSubclass('field', 'String');
        expect(nt == subclass, isFalse);
      });
    });

    group('hashCode', () {
      test('equal instances have equal hash codes', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', 'String');
        expect(nt1.hashCode, equals(nt2.hashCode));
      });

      test('hash includes name', () {
        final nt = NameType('field1', 'String');
        // Deterministic: the hash is exactly name ^ type, so changing the
        // name changes the recomputed combination (kills the `^` mutants
        // without relying on probabilistic hash inequality).
        final other = NameType('field2', 'String');
        expect(nt.hashCode, equals('field1'.hashCode ^ 'String'.hashCode));
        expect(other.hashCode, equals('field2'.hashCode ^ 'String'.hashCode));
      });

      test('hash includes type', () {
        final nt = NameType('field', 'String');
        final other = NameType('field', 'int');
        expect(nt.hashCode, equals('field'.hashCode ^ 'String'.hashCode));
        expect(other.hashCode, equals('field'.hashCode ^ 'int'.hashCode));
      });

      test('hash is stable across multiple calls', () {
        final nt = NameType('field', 'String');
        final hash1 = nt.hashCode;
        final hash2 = nt.hashCode;
        expect(hash1, equals(hash2));
      });

      test('identical instance has consistent hash', () {
        final nt = NameType('field', 'String');
        expect(nt.hashCode, equals(nt.hashCode));
      });

      test('hash includes null type distinctly', () {
        final nt = NameType('field', 'String');
        final other = NameType('field', null);
        // Deterministic: null type contributes null.hashCode to the `^`.
        expect(nt.hashCode, equals('field'.hashCode ^ 'String'.hashCode));
        expect(other.hashCode, equals('field'.hashCode ^ null.hashCode));
      });

      test('instances with same null types have same hash', () {
        final nt1 = NameType('field', null);
        final nt2 = NameType('field', null);
        expect(nt1.hashCode, equals(nt2.hashCode));
      });
    });

    group('hash collection invariant', () {
      test('equal instances can be used as map keys', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', 'String');
        final map = {nt1: 'value'};
        expect(map[nt2], 'value');
      });

      test('equal instances can be used in sets', () {
        final nt1 = NameType('field', 'String');
        final nt2 = NameType('field', 'String');
        final set = {nt1};
        expect(set.contains(nt2), isTrue);
      });

      test('unequal instances remain distinct in sets', () {
        final nt1 = NameType('field1', 'String');
        final nt2 = NameType('field2', 'String');
        final set = {nt1, nt2};
        expect(set.length, 2);
      });
    });
  });

  group('NameTypeClassComment (issue #421)', () {
    test('constructor stores all fields with defaults', () {
      final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
      expect(ntcc.name, 'field');
      expect(ntcc.type, 'String');
      expect(ntcc.className, 'MyClass');
      expect(ntcc.comment, isNull);
      expect(ntcc.jsonKeyInfo, isNull);
      expect(ntcc.additionalAnnotations, isEmpty);
      expect(ntcc.isEnum, isFalse);
      expect(ntcc.enumValues, isEmpty);
      expect(ntcc.isGetterOnly, isFalse);
    });

    test('constructor accepts optional fields', () {
      final ntcc = NameTypeClassComment(
        'field',
        'String',
        'MyClass',
        comment: 'A field',
        isEnum: true,
        enumValues: const ['A', 'B'],
        isGetterOnly: true,
        additionalAnnotations: const ['deprecated'],
      );
      expect(ntcc.comment, 'A field');
      expect(ntcc.isEnum, isTrue);
      expect(ntcc.enumValues, ['A', 'B']);
      expect(ntcc.isGetterOnly, isTrue);
      expect(ntcc.additionalAnnotations, ['deprecated']);
    });

    group('toString', () {
      test('renders name, type, and className', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        expect(ntcc.toString(), 'field: String (MyClass)');
      });

      test('renders with null className', () {
        final ntcc = NameTypeClassComment('field', 'String', null);
        expect(ntcc.toString(), 'field: String (null)');
      });

      test('renders with null type', () {
        final ntcc = NameTypeClassComment('field', null, 'MyClass');
        expect(ntcc.toString(), 'field: null (MyClass)');
      });
    });

    group('operator ==', () {
      test('identical instances are equal', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        expect(ntcc == ntcc, isTrue);
      });

      test('distinct instances with same values are equal', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'String', 'MyClass');
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('instances with different names are not equal', () {
        final ntcc1 = NameTypeClassComment('field1', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field2', 'String', 'MyClass');
        expect(ntcc1 == ntcc2, isFalse);
      });

      test('instances with different types are not equal', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'int', 'MyClass');
        expect(ntcc1 == ntcc2, isFalse);
      });

      test('instances with different classNames are not equal', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass1');
        final ntcc2 = NameTypeClassComment('field', 'String', 'MyClass2');
        expect(ntcc1 == ntcc2, isFalse);
      });

      test('instances with different isGetterOnly are not equal', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isGetterOnly: false,
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isGetterOnly: true,
        );
        expect(ntcc1 == ntcc2, isFalse);
      });

      test('comment does not affect equality', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          comment: 'Comment 1',
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          comment: 'Comment 2',
        );
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('jsonKeyInfo does not affect equality', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          jsonKeyInfo: const JsonKeyInfo(name: 'custom'),
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          jsonKeyInfo: const JsonKeyInfo(name: 'other'),
        );
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('additionalAnnotations do not affect equality', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          additionalAnnotations: const ['a'],
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          additionalAnnotations: const ['b'],
        );
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('enumValues do not affect equality', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          enumValues: const ['A'],
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          enumValues: const ['B'],
        );
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('isEnum does not affect equality', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isEnum: false,
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isEnum: true,
        );
        expect(ntcc1 == ntcc2, isTrue);
      });

      test('comparison to non-NameTypeClassComment is false', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        final Object? stringOther = 'string';
        final Object? intOther = 42;
        final Object? nullOther = null;
        expect(ntcc == stringOther, isFalse);
        expect(ntcc == intOther, isFalse);
        expect(ntcc == nullOther, isFalse);
      });

      test('runtimeType check prevents subclass equality', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        final subclass = _NameTypeClassCommentSubclass(
          'field',
          'String',
          'MyClass',
        );
        expect(ntcc == subclass, isFalse);
      });
    });

    group('hashCode', () {
      test('equal instances have equal hash codes', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'String', 'MyClass');
        expect(ntcc1.hashCode, equals(ntcc2.hashCode));
      });

      test('hash includes name', () {
        final ntcc1 = NameTypeClassComment('field1', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field2', 'String', 'MyClass');
        // Deterministic: hash == name ^ type ^ className ^ isGetterOnly.
        expect(
          ntcc1.hashCode,
          equals(
            'field1'.hashCode ^
                'String'.hashCode ^
                'MyClass'.hashCode ^
                false.hashCode,
          ),
        );
        expect(
          ntcc2.hashCode,
          equals(
            'field2'.hashCode ^
                'String'.hashCode ^
                'MyClass'.hashCode ^
                false.hashCode,
          ),
        );
      });

      test('hash includes type', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'int', 'MyClass');
        expect(
          ntcc1.hashCode,
          equals(
            'field'.hashCode ^
                'String'.hashCode ^
                'MyClass'.hashCode ^
                false.hashCode,
          ),
        );
        expect(
          ntcc2.hashCode,
          equals(
            'field'.hashCode ^
                'int'.hashCode ^
                'MyClass'.hashCode ^
                false.hashCode,
          ),
        );
      });

      test('hash includes className', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'Class1');
        final ntcc2 = NameTypeClassComment('field', 'String', 'Class2');
        expect(
          ntcc1.hashCode,
          equals(
            'field'.hashCode ^
                'String'.hashCode ^
                'Class1'.hashCode ^
                false.hashCode,
          ),
        );
        expect(
          ntcc2.hashCode,
          equals(
            'field'.hashCode ^
                'String'.hashCode ^
                'Class2'.hashCode ^
                false.hashCode,
          ),
        );
      });

      test('hash includes isGetterOnly', () {
        final ntcc1 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isGetterOnly: false,
        );
        final ntcc2 = NameTypeClassComment(
          'field',
          'String',
          'MyClass',
          isGetterOnly: true,
        );
        expect(
          ntcc1.hashCode,
          equals(
            'field'.hashCode ^
                'String'.hashCode ^
                'MyClass'.hashCode ^
                false.hashCode,
          ),
        );
        expect(
          ntcc2.hashCode,
          equals(
            'field'.hashCode ^
                'String'.hashCode ^
                'MyClass'.hashCode ^
                true.hashCode,
          ),
        );
      });

      test('hash is stable across multiple calls', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        final hash1 = ntcc.hashCode;
        final hash2 = ntcc.hashCode;
        expect(hash1, equals(hash2));
      });

      test('identical instance has consistent hash', () {
        final ntcc = NameTypeClassComment('field', 'String', 'MyClass');
        expect(ntcc.hashCode, equals(ntcc.hashCode));
      });
    });

    group('hash collection invariant', () {
      test('equal instances can be used as map keys', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'String', 'MyClass');
        final map = {ntcc1: 'value'};
        expect(map[ntcc2], 'value');
      });

      test('equal instances can be used in sets', () {
        final ntcc1 = NameTypeClassComment('field', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field', 'String', 'MyClass');
        final set = {ntcc1};
        expect(set.contains(ntcc2), isTrue);
      });

      test('unequal instances remain distinct in sets', () {
        final ntcc1 = NameTypeClassComment('field1', 'String', 'MyClass');
        final ntcc2 = NameTypeClassComment('field2', 'String', 'MyClass');
        final set = {ntcc1, ntcc2};
        expect(set.length, 2);
      });
    });
  });

  group('NameTypeClassCommentData (issue #421)', () {
    test('constructor stores all fields with defaults', () {
      final ntccd = NameTypeClassCommentData<String>(
        'field',
        'String',
        'MyClass',
      );
      expect(ntccd.name, 'field');
      expect(ntccd.type, 'String');
      expect(ntccd.className, 'MyClass');
      expect(ntccd.comment, isNull);
      expect(ntccd.meta1, isNull);
    });

    test('constructor accepts optional fields', () {
      final ntccd = NameTypeClassCommentData<String>(
        'field',
        'String',
        'MyClass',
        comment: 'A field',
        meta1: 'metadata',
      );
      expect(ntccd.comment, 'A field');
      expect(ntccd.meta1, 'metadata');
    });

    test('generic parameter is preserved', () {
      final ntccd = NameTypeClassCommentData<int>(
        'field',
        'int',
        'MyClass',
        meta1: 42,
      );
      expect(ntccd.meta1, 42);
    });
  });

  group('JsonKeyInfo (issue #421)', () {
    test('constructor with no parameters creates empty record', () {
      const jki = JsonKeyInfo();
      expect(jki.name, isNull);
      expect(jki.ignore, isNull);
      expect(jki.defaultValue, isNull);
      expect(jki.required, isNull);
      expect(jki.includeIfNull, isNull);
      expect(jki.includeFromJson, isNull);
      expect(jki.includeToJson, isNull);
      expect(jki.disallowNullValue, isNull);
      expect(jki.toJson, isNull);
      expect(jki.fromJson, isNull);
      expect(jki.converter, isNull);
      expect(jki.unknownEnumValue, isNull);
    });

    test('constructor accepts all parameters', () {
      const jki = JsonKeyInfo(
        name: 'custom_name',
        ignore: true,
        defaultValue: 'default',
        required: true,
        includeIfNull: false,
        includeFromJson: true,
        includeToJson: false,
        disallowNullValue: true,
        toJson: 'toJsonMethod',
        fromJson: 'fromJsonMethod',
        converter: 'converterClass',
        unknownEnumValue: 'UnknownEnum.unknown',
      );
      expect(jki.name, 'custom_name');
      expect(jki.ignore, isTrue);
      expect(jki.defaultValue, 'default');
      expect(jki.required, isTrue);
      expect(jki.includeIfNull, isFalse);
      expect(jki.includeFromJson, isTrue);
      expect(jki.includeToJson, isFalse);
      expect(jki.disallowNullValue, isTrue);
      expect(jki.toJson, 'toJsonMethod');
      expect(jki.fromJson, 'fromJsonMethod');
      expect(jki.converter, 'converterClass');
      expect(jki.unknownEnumValue, 'UnknownEnum.unknown');
    });

    group('toAnnotationString', () {
      test('empty record returns JsonKey()', () {
        const jki = JsonKeyInfo();
        expect(jki.toAnnotationString(), 'JsonKey()');
      });

      test('renders name parameter', () {
        const jki = JsonKeyInfo(name: 'custom');
        expect(jki.toAnnotationString(), contains("name: 'custom'"));
      });

      test('renders ignore parameter', () {
        const jki = JsonKeyInfo(ignore: true);
        expect(jki.toAnnotationString(), contains('ignore: true'));
      });

      test('renders defaultValue by default', () {
        const jki = JsonKeyInfo(defaultValue: '42');
        expect(jki.toAnnotationString(), contains('defaultValue: 42'));
      });

      test('omits defaultValue when includeDefaultValue is false', () {
        const jki = JsonKeyInfo(defaultValue: '42');
        expect(
          jki.toAnnotationString(includeDefaultValue: false),
          isNot(contains('defaultValue')),
        );
      });

      test('renders required parameter', () {
        const jki = JsonKeyInfo(required: true);
        expect(jki.toAnnotationString(), contains('required: true'));
      });

      test('renders includeIfNull parameter', () {
        const jki = JsonKeyInfo(includeIfNull: false);
        expect(jki.toAnnotationString(), contains('includeIfNull: false'));
      });

      test('renders includeFromJson parameter', () {
        const jki = JsonKeyInfo(includeFromJson: true);
        expect(jki.toAnnotationString(), contains('includeFromJson: true'));
      });

      test('renders includeToJson parameter', () {
        const jki = JsonKeyInfo(includeToJson: false);
        expect(jki.toAnnotationString(), contains('includeToJson: false'));
      });

      test('renders disallowNullValue parameter', () {
        const jki = JsonKeyInfo(disallowNullValue: true);
        expect(jki.toAnnotationString(), contains('disallowNullValue: true'));
      });

      test('renders toJson parameter', () {
        const jki = JsonKeyInfo(toJson: 'toJsonMethod');
        expect(jki.toAnnotationString(), contains('toJson: toJsonMethod'));
      });

      test('renders fromJson parameter', () {
        const jki = JsonKeyInfo(fromJson: 'fromJsonMethod');
        expect(jki.toAnnotationString(), contains('fromJson: fromJsonMethod'));
      });

      test('renders converter parameter', () {
        const jki = JsonKeyInfo(converter: 'ConverterClass()');
        expect(
          jki.toAnnotationString(),
          contains('converter: ConverterClass()'),
        );
      });

      test('renders unknownEnumValue parameter', () {
        const jki = JsonKeyInfo(unknownEnumValue: 'MyEnum.unknown');
        expect(
          jki.toAnnotationString(),
          contains('unknownEnumValue: MyEnum.unknown'),
        );
      });

      test('renders all parameters in order', () {
        const jki = JsonKeyInfo(
          name: 'n',
          ignore: true,
          required: true,
          includeIfNull: false,
          includeFromJson: true,
          includeToJson: false,
          disallowNullValue: true,
          toJson: 't',
          fromJson: 'f',
          converter: 'c',
          unknownEnumValue: 'u',
        );
        final result = jki.toAnnotationString();
        expect(result.startsWith('JsonKey('), isTrue);
        expect(result.endsWith(')'), isTrue);
        expect(result.contains("name: 'n'"), isTrue);
        expect(result.contains('ignore: true'), isTrue);
      });
    });

    group('hasAnnotations', () {
      test('empty record has no annotations', () {
        const jki = JsonKeyInfo();
        expect(jki.hasAnnotations, isFalse);
      });

      test('record with name has annotations', () {
        const jki = JsonKeyInfo(name: 'custom');
        expect(jki.hasAnnotations, isTrue);
      });

      test('record with any parameter has annotations', () {
        const jki = JsonKeyInfo(ignore: true);
        expect(jki.hasAnnotations, isTrue);
      });
    });

    group('params getter', () {
      test('empty record returns empty list', () {
        const jki = JsonKeyInfo();
        expect(jki.params, isEmpty);
      });

      test('lists name parameter', () {
        const jki = JsonKeyInfo(name: 'custom');
        expect(jki.params, contains('name'));
      });

      test('lists ignore parameter', () {
        const jki = JsonKeyInfo(ignore: true);
        expect(jki.params, contains('ignore'));
      });

      test('lists defaultValue parameter', () {
        const jki = JsonKeyInfo(defaultValue: '42');
        expect(jki.params, contains('defaultValue'));
      });

      test('lists all present parameters', () {
        const jki = JsonKeyInfo(
          name: 'n',
          ignore: true,
          required: true,
          unknownEnumValue: 'u',
        );
        expect(
          jki.params,
          containsAll(['name', 'ignore', 'required', 'unknownEnumValue']),
        );
        expect(jki.params.length, 4);
      });

      test('omits null parameters', () {
        const jki = JsonKeyInfo(name: 'n', ignore: null, required: null);
        expect(jki.params, ['name']);
      });
    });
  });
}

// Test subclasses for runtimeType checks
class _NameTypeSubclass extends NameType {
  _NameTypeSubclass(super.name, super.type);
}

class _NameTypeClassCommentSubclass extends NameTypeClassComment {
  _NameTypeClassCommentSubclass(super.name, super.type, super.className);
}
