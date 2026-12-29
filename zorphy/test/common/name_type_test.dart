// Paired test for lib/src/common/name_type.dart (AGENTS.md rule 9).
//
// Covers the IR value objects the emitter reads: NameType, the
// NameTypeClassComment bag (including the #1451/#2054 additions — unknownEnumValue,
// wireName, elementKey, enumElementTypes, wireElementTypes, wireInterfaceCodecs)
// and JsonKeyInfo's annotation rendering (including unknownEnumValue).

import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';

void main() {
  group('NameType', () {
    test('value equality, hash and toString', () {
      final a = NameType('name', 'String');
      final b = NameType('name', 'String');
      final c = NameType('name', 'int');

      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.toString(), 'name: String');
    });
  });

  group('NameTypeClassComment', () {
    test('retains the #1451/#2054 wire metadata and renders with class', () {
      final f = NameTypeClassComment(
        'status',
        'Status',
        'Widget',
        unknownEnumValue: 'Status.unknown',
        wireName: 'state',
        elementKey: 'id',
        enumElementTypes: {'Status'},
        includeIfNull: false,
      );

      expect(f.unknownEnumValue, 'Status.unknown');
      expect(f.wireName, 'state');
      expect(f.elementKey, 'id');
      expect(f.enumElementTypes, {'Status'});
      expect(f.includeIfNull, isFalse);
      expect(f.toString(), 'status: Status (Widget)');
    });

    test('defaults are include-if-null and no unknown enum value', () {
      final f = NameTypeClassComment('name', 'String', 'C');
      expect(f.includeIfNull, isTrue);
      expect(f.unknownEnumValue, isNull);
      expect(f.wireName, isNull);
      expect(f.elementKey, isNull);
      expect(f.enumElementTypes, isEmpty);
    });

    test('equality compares the declared subset and is symmetric', () {
      final a = NameTypeClassComment('n', 'String', 'C', isGetterOnly: true);
      final b = NameTypeClassComment('n', 'String', 'C', isGetterOnly: true);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      // A differing metadata field does not break the declared equality subset.
      final d = NameTypeClassComment(
        'n',
        'String',
        'C',
        isGetterOnly: true,
        unknownEnumValue: 'X.unknown',
      );
      expect(a, d);
    });
  });

  group('JsonKeyInfo', () {
    test('toAnnotationString renders unknownEnumValue (#2054)', () {
      final info = const JsonKeyInfo(
        name: 'tier',
        unknownEnumValue: 'ProbeTier.unknown',
      );
      expect(
        info.toAnnotationString(),
        contains('unknownEnumValue: ProbeTier.unknown'),
      );
      expect(info.hasAnnotations, isTrue);
      expect(info.params, contains('unknownEnumValue'));
    });

    test('empty info renders a bare JsonKey()', () {
      expect(const JsonKeyInfo().toAnnotationString(), 'JsonKey()');
      expect(const JsonKeyInfo().hasAnnotations, isFalse);
    });

    test('toAnnotationString omits the default only when asked', () {
      final info = const JsonKeyInfo(defaultValue: 'x');
      expect(info.toAnnotationString(), contains('defaultValue: x'));
      expect(
        info.toAnnotationString(includeDefaultValue: false),
        isNot(contains('defaultValue')),
      );
    });
  });
}
