import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

/// Pairs with `lib/src/migration/v3_codemod/codemod_json_key.dart`
/// (AGENTS.md §3.9, issue #1118).
///
/// The bridge between `@JsonKey` and `@ZorphyField`, and the
/// `json_annotation` import bookkeeping that goes with it.
void main() {
  const codemod = V3Codemod();

  group('the @JsonKey -> @ZorphyField bridge', () {
    test('name: becomes wireName:', () {
      final out = codemod.transform('''
@Zorphy2()
class \$User {
  @JsonKey(name: 'user_name')
  final String name;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'user_name')"));
      expect(out, isNot(contains('@JsonKey')));
    });

    test('ignore: is carried unchanged', () {
      final out = codemod.transform('''
@Zorphy2()
class \$User {
  @JsonKey(ignore: true)
  final String name;
}
''');
      expect(out, contains('@ZorphyField(ignore: true)'));
    });

    test('an unsupported option is dropped but named in a TODO', () {
      final out = codemap('''
@Zorphy2()
class \$User {
  @JsonKey(name: 'n', defaultValue: 1)
  final int n;
}
''');
      expect(out, contains("@ZorphyField(wireName: 'n')"));
      expect(
        out,
        contains(
          '// TODO(zorphy-migrate): @JsonKey option(s) not supported by '
          '@ZorphyField: defaultValue',
        ),
      );
    });

    test('a positional argument is unsupported and named', () {
      final out = codemap('''
@Zorphy2()
class \$User {
  @JsonKey('n')
  final int n;
}
''');
      expect(out, contains('@ZorphyField()'));
      expect(out, contains("not supported by @ZorphyField: 'n'"));
    });

    test('the archetype prefix is preserved', () {
      final out = codemod.transform('''
import 'package:zorphy/zorphy.dart' as z;

@z.Zorphy2()
class \$User {
  @JsonKey(name: 'n')
  final int n;
}
''');
      expect(out, contains("@z.ZorphyField(wireName: 'n')"));
    });

    test('a class without an archetype is untouched', () {
      const source = '''
class Plain {
  @JsonKey(name: 'n')
  final int n;
}
''';
      expect(codemod.transform(source), source);
    });
  });

  group('the json_annotation import', () {
    test('is added when a @JsonKey survives in a Zorphy file', () {
      final out = codemod.transform('''
@Zorphy2()
class \$User {}

@JsonKey(name: 'top')
const top = 1;
''');
      expect(
        out,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
    });

    test('is removed once the bridge consumed every @JsonKey', () {
      final out = codemod.transform('''
import 'package:json_annotation/json_annotation.dart';

@Zorphy2()
class \$User {
  @JsonKey(name: 'n')
  final int n;
}
''');
      expect(out, isNot(contains('json_annotation')));
    });

    test('is kept while another json_annotation symbol is referenced', () {
      final out = codemod.transform('''
import 'package:json_annotation/json_annotation.dart';

@JsonSerializable()
@Zorphy2()
class \$User {
  @JsonKey(name: 'n')
  final int n;
}
''');
      expect(
        out,
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
    });

    test('is not added to a file without a Zorphy archetype', () {
      const source = '''
@JsonSerializable()
class Plain {
  @JsonKey(name: 'n')
  final int n;
}
''';
      expect(codemod.transform(source), source);
    });
  });

  /// Issue #1460 - `@JsonKey(includeIfNull:/unknownEnumValue:)` are native
  /// `@ZorphyField` options since #1275; the codemod must carry them instead
  /// of dropping them into a TODO.
  group('issue 1460 - JsonKey options carried to ZorphyField (#4)', () {
    test('includeIfNull is carried to ZorphyField(includeIfNull:)', () {
      final out = codemap(r'''
@Zorphy2()
class $User {
  @JsonKey(includeIfNull: false)
  final String? nickname;
}
''');
      expect(out, contains('@ZorphyField(includeIfNull: false)'));
      expect(out, isNot(contains('not supported by @ZorphyField')));
    });

    test('unknownEnumValue is carried to ZorphyField(unknownEnumValue:)', () {
      final out = codemap(r'''
enum Status { unknown, active }

@Zorphy2()
class $User {
  @JsonKey(unknownEnumValue: Status.unknown)
  final Status state;
}
''');
      expect(out, contains('@ZorphyField(unknownEnumValue: Status.unknown)'));
      expect(out, isNot(contains('not supported by @ZorphyField')));
    });

    test('supported and unsupported options are kept and named separately', () {
      final out = codemap(r'''
@Zorphy2()
class $User {
  @JsonKey(name: 'n', includeIfNull: false, defaultValue: 1)
  final int n;
}
''');
      expect(
        out,
        contains("@ZorphyField(wireName: 'n', includeIfNull: false)"),
      );
      expect(out, contains('not supported by @ZorphyField: defaultValue'));
    });
  });
}

/// `transform`, spelled out so the option tests read as one call.
String codemap(String source) => const V3Codemod().transform(source);
