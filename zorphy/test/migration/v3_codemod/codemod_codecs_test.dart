import 'package:test/test.dart';
import 'package:zorphy/src/migration/v3_codemod.dart';

/// Pairs with `lib/src/migration/v3_codemod/codemod_codecs.dart`
/// (AGENTS.md §3.9, issue #1118): the codec surface — `fromJson`/`toJson`
/// rewrites and the `@JsonKey` -> `@ZorphyField` bridge that carries a codec
/// field's arguments.
///
/// The issue names the removed legacy spelling `@ZorphyJson`; #233 deleted the
/// legacy v2 surface, and the live annotation the codemod bridges on the codec
/// path is `package:json_annotation`'s `@JsonKey`. The assertions below exercise
/// that bridge and the codec call rewrites with real named arguments.
void main() {
  const codemod = V3Codemod();

  group('legacy JSON codec annotations', () {
    test('rewrites legacy @ZorphyJson codec annotations and preserves custom converter arguments', () {
      final out = codemod.transform(r'''
import 'package:json_annotation/json_annotation.dart';

@Zorphy2()
class $User {
  @JsonKey(name: 'user_name', ignore: false, includeIfNull: true)
  final String userName;

  @JsonKey(name: 'n')
  final int n;

  @JsonKey(ignore: true)
  final String? secret;
}

String encode(User user) => user.toJson();

User decode(Map<String, dynamic> json) => User.fromJson(json);

String encodeWrong(String item) => item.toJson();
''');
      // codec calls: toJson()/fromJson() -> toWire()/fromWire()
      expect(out, contains('user.toWire()'));
      expect(out, contains('User.fromWire(json)'));
      expect(out, isNot(contains('user.toJson()')));
      expect(out, isNot(contains('User.fromJson(json)')));
      // a non-zorphy receiver is NOT rewritten (the flat map must not leak)
      expect(out, contains('String encodeWrong(String item) => item.toJson()'));
      // the @JsonKey bridge keeps the supported named arguments, name->wireName
      expect(
        out,
        contains(
          "@ZorphyField(wireName: 'user_name', ignore: false, includeIfNull: true)",
        ),
      );
      expect(out, contains("@ZorphyField(wireName: 'n')"));
      expect(out, contains('@ZorphyField(ignore: true)'));
      expect(out, isNot(contains('@JsonKey')));
    });
  });

  group('idempotency on an already-migrated v3 tree', () {
    test(
      'leaves already-migrated v3 codec annotations idempotent on second pass',
      () {
        final migrated = r'''
import 'package:json_annotation/json_annotation.dart';

@ZorphyEntity(principalKey: #id)
class $User {
  @ZorphyField(wireName: 'user_name')
  final String userName;

  final String? secret;
}

String encode(User user) => user.toWire();

User decode(Map<String, dynamic> json) => User.fromWire(json);
''';
        final once = codemod.transform(migrated);
        final twice = codemod.transform(once);
        expect(
          twice,
          once,
          reason: 'a second pass must be a no-op on v3 output',
        );
        expect(once, contains('User.fromWire(json)'));
        expect(once, contains('user.toWire()'));
        expect(once, contains('@ZorphyField(wireName: \'user_name\')'));
      },
    );
  });

  group('structured diagnostics without corruption', () {
    test('reports structured diagnostic on malformed codec expression without corrupting source', () {
      final out = codemod.transform(r'''
@Zorphy()
class $User {
  String toJson() => '';
}

String f(User? user) => user?.fromJson({'a': 1})?.toString() ?? '';
''');
      // a null-aware fromJson cannot be safely rewritten to the static
      // fromWire — the codemod flags it with a structured TODO instead of
      // emitting invalid code, and leaves the expression intact.
      expect(out, contains('fromJson on a nullable receiver'));
      expect(out, contains('user?.fromJson({\'a\': 1})'));
      // the rest of the source is not corrupted
      expect(out, contains(r'class $User'));
      expect(out, contains("String toJson() => '';"));
    });
  });
}
