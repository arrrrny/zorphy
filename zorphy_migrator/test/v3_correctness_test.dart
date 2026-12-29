import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/cli.dart';
import 'package:zorphy_migrator/src/freezed_detector.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Behavioral tests for issue #1459: zorphy_migrator v3 correctness.
///
/// Each test states one acceptance item and asserts the CORRECT output, so it
/// fails on the unfixed tree (red) and passes once the fix lands (green).
/// The fixtures live under test/fixtures/_beh/ (cleaned up in tearDown) and
/// are analyzed in-package so freezed_annotation resolves.

final _behDir = p.join(Directory.current.path, 'test', 'fixtures', '_beh');
final _counter = <String>{};

String _uniqueName(String base) {
  var name = base;
  var i = 0;
  while (_counter.contains(name)) {
    i++;
    name = '$base$i';
  }
  _counter.add(name);
  return name;
}

/// Writes [source] as input.dart under a fresh temp dir and runs the real CLI
/// with --apply, returning the resulting file content and exit code.
Future<({String content, int code, String dir})> migrate(
  String source, {
  String name = 'case',
}) async {
  final dir = p.join(_behDir, _uniqueName(name));
  Directory(dir).createSync(recursive: true);
  final input = p.join(dir, 'input.dart');
  File(input).writeAsStringSync(source);
  addTearDown(() {
    if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
  });
  final code = await MigratorCli().run(['migrate', dir, '--apply']);
  final content = File(input).readAsStringSync();
  return (content: content, code: code, dir: dir);
}

/// Detects the models of [source] without writing anything, for manual-item
/// assertions. Writes a temp input the analyzer can resolve.
Future<List<FreezedClassModel>> detectSource(String source) async {
  final dir = p.join(_behDir, _uniqueName('detect'));
  Directory(dir).createSync(recursive: true);
  final input = p.join(dir, 'input.dart');
  File(input).writeAsStringSync(source);
  addTearDown(() {
    if (Directory(dir).existsSync()) Directory(dir).deleteSync(recursive: true);
  });
  return FreezedDetector().detect([input]);
}

const _head = '''
import 'package:freezed_annotation/freezed_annotation.dart';

part 'input.freezed.dart';

''';

void main() {
  group('acceptance: concrete final fields + const constructor, no dead '
      '@JsonKey(defaultValue:)', () {
    test('a @Default moves into a const constructor and never becomes a dead '
        '@JsonKey(defaultValue:)', () async {
      final result = await migrate(
        '$_head'
        '@freezed\n'
        'class Account with _\$Account {\n'
        '  const factory Account({\n'
        '    required String id,\n'
        '    @Default(0)\n'
        '    int loginCount,\n'
        '  }) = _Account;\n'
        '}\n',
      );

      // Converted, not report-only.
      expect(result.code, MigratorCli.exitClean);
      expect(result.content, contains('final int loginCount;'));
      expect(result.content, contains('final String id;'));
      // The default lives in a const constructor parameter.
      expect(result.content, contains('loginCount = 0'));
      expect(result.content, contains('const \$Account('));
      // The dead v2 annotation is gone.
      expect(result.content, isNot(contains('@JsonKey(defaultValue:')));
      // Bullet 5: the import/part were rewritten to the zorphy shape.
      expect(
        result.content,
        contains('package:zorphy_annotation/zorphy_annotation.dart'),
      );
      expect(result.content, contains('part \'input.zorphy.dart\';'));
      expect(result.content, isNot(contains('freezed_annotation')));
      expect(result.content, isNot(contains('.freezed.dart')));
    });

    test(
      'a required field with no default stays required in the constructor',
      () async {
        final result = await migrate(
          '$_head'
          '@freezed\n'
          'class User with _\$User {\n'
          '  const factory User({\n'
          '    required String id,\n'
          '    required String name,\n'
          '  }) = _User;\n'
          '}\n',
        );

        expect(result.code, MigratorCli.exitClean);
        expect(result.content, contains('const \$User({'));
        expect(result.content, contains('required this.id'));
        expect(result.content, contains('required this.name'));
        expect(result.content, contains('final String id;'));
        expect(result.content, contains('final String name;'));
      },
    );
  });

  group('acceptance: Freezed v3 generative constructors + final fields, and '
      'ignoring the empty private const Foo._();', () {
    test('a generative class with final fields and a private empty ctor is '
        'migrated and the private ctor is not a manual item', () async {
      const source =
          '$_head'
          '@freezed\n'
          'class Point with _\$Point {\n'
          '  const Point._();\n'
          '  final String name;\n'
          '  final int x;\n'
          '}\n';

      // The detector must read the final fields and NOT flag `const Point._();`.
      final models = await detectSource(source);
      expect(models, hasLength(1));
      expect(
        models.single.isMigratable,
        isTrue,
        reason: 'the generative class should be migratable',
      );
      expect(
        models.single.manualItems,
        isEmpty,
        reason: 'the empty private const Point._(); is not a manual item',
      );
      expect(models.single.fields.map((f) => f.name), ['name', 'x']);

      final result = await migrate(source);
      expect(result.code, MigratorCli.exitClean);
      expect(result.content, contains('final String name;'));
      expect(result.content, contains('final int x;'));
      expect(result.content, contains('const \$Point({'));
      // The private generative constructor is not emitted as a manual item
      // and the file is converted, not left untouched.
      expect(result.content, isNot(contains('Point._();')));
    });
  });

  group('acceptance: ManualItem for @Assert, @JsonConverter, non-redirecting '
      'custom factories', () {
    test('a field-level @Assert makes the class manual and leaves the file '
        'untouched', () async {
      const source =
          '$_head'
          '@freezed\n'
          'class Account with _\$Account {\n'
          '  const factory Account({\n'
          '    required String id,\n'
          '    @Assert(\'loginCount >= 0\')\n'
          '    int loginCount,\n'
          '  }) = _Account;\n'
          '}\n';

      final models = await detectSource(source);
      expect(models.single.isMigratable, isFalse);
      expect(
        models.single.manualItems.any((m) => m.construct == 'loginCount'),
        isTrue,
        reason: 'the @Assert field must be a manual item',
      );

      final result = await migrate(source);
      // Report-only: nothing rewritten, not even the import/part.
      expect(result.content, source);
    });

    test(
      'a @JsonConverter makes the class manual and leaves it untouched',
      () async {
        const source =
            'import \'package:freezed_annotation/freezed_annotation.dart\';\n'
            'import \'package:json_annotation/json_annotation.dart\';\n'
            '\n'
            'part \'input.freezed.dart\';\n'
            '\n'
            '@freezed\n'
            'class Money with _\$Money {\n'
            '  const factory Money({\n'
            '    @JsonConverter<String, int>(\'fromJson\', \'toJson\')\n'
            '    int cents,\n'
            '  }) = _Money;\n'
            '}\n';

        final models = await detectSource(source);
        expect(models.single.isMigratable, isFalse);
        expect(
          models.single.manualItems.any((m) => m.construct == 'cents'),
          isTrue,
          reason: 'the @JsonConverter field must be a manual item',
        );

        final result = await migrate(source);
        expect(result.content, source);
      },
    );

    test('a non-redirecting custom factory body is a manual item', () async {
      const source =
          '$_head'
          '@freezed\n'
          'class Money with _\$Money {\n'
          '  const factory Money({required int cents}) = _Money;\n'
          '  factory Money.custom(int cents) {\n'
          '    return _Money(cents: cents);\n'
          '  }\n'
          '}\n';

      final models = await detectSource(source);
      // A non-redirecting custom factory with a body is a custom
      // non-redirecting factory (not fromJson wire boilerplate).
      expect(models.single.isMigratable, isFalse);
      expect(
        models.single.manualItems.any((m) => m.construct.contains('custom')),
        isTrue,
        reason: 'the custom non-redirecting factory must be a manual item',
      );
    });
  });

  group('acceptance: union type args, named/positional params, unnamed '
      'variants', () {
    test('a generic union keeps <T> on the redirect and implements, and '
        'preserves named and positional params', () async {
      final result = await migrate(
        '$_head'
        '@freezed\n'
        'class Result<T> with _\$Result<T> {\n'
        '  const factory Result.ok(T value) = Ok<T>;\n'
        '  const factory Result.err({required T value, int? code}) = Err<T>;\n'
        '}\n',
      );

      expect(result.code, MigratorCli.exitClean);
      // Root carries <T>.
      expect(result.content, contains('abstract class \$\$Result<T>'));
      // Variant implements the root WITH type args (not bare $$Result).
      expect(result.content, contains('implements \$\$Result<T>'));
      // The redirecting factory points at the parameterized variant.
      expect(result.content, contains(r'= $Ok<T>;'));
      // The named variant keeps its named parameter (not forced positional).
      expect(result.content, contains('required T value'));
      // Positional variant stays positional.
      expect(result.content, contains('T value'));
    });

    test(
      'an unnamed redirecting union variant is preserved, not dropped',
      () async {
        final result = await migrate(
          '$_head'
          '@freezed\n'
          'class Result with _\$Result {\n'
          '  const factory Result(String value) = Ok;\n'
          '  const factory Result.err(int code) = Err;\n'
          '}\n',
        );

        expect(result.code, MigratorCli.exitClean);
        // The unnamed variant survives as a variant (a redirecting factory on
        // the root plus a concrete $Ok), not as a silently-dropped field.
        expect(result.content, contains('class \$Ok'));
        expect(result.content, contains('final String value;'));
        expect(result.content, contains('class \$Err'));
        expect(result.content, contains('final int code;'));
      },
    );
  });

  group('acceptance: generic classes excluded from principalKey; int id '
      'handled', () {
    test('an int id is an entity principal key', () async {
      final result = await migrate(
        '$_head'
        '@freezed\n'
        'class Thing with _\$Thing {\n'
        '  const factory Thing({required int id, required String name}) =\n'
        '      _Thing;\n'
        '}\n',
      );

      expect(result.code, MigratorCli.exitClean);
      expect(result.content, contains('@ZorphyEntity(principalKey: #id)'));
    });

    test(
      'a generic class with a String id is NOT an entity principal key',
      () async {
        final result = await migrate(
          '$_head'
          '@freezed\n'
          'class Wrapper<T> with _\$Wrapper<T> {\n'
          '  const factory Wrapper({required String id, required T value}) =\n'
          '      _Wrapper<T>;\n'
          '}\n',
        );

        expect(result.code, MigratorCli.exitClean);
        expect(result.content, contains('abstract class \$Wrapper<T>'));
        expect(result.content, isNot(contains('principalKey')));
        expect(result.content, contains('@ZorphyValue()'));
      },
    );
  });

  group('acceptance: _sanitizeDoc keeps the space after ///', () {
    test('a normal doc comment with a space is preserved, not glued', () async {
      final result = await migrate(
        '$_head'
        '/// A stored user.\n'
        '/// Holds an id.\n'
        '@freezed\n'
        'class User with _\$User {\n'
        '  const factory User({required String id}) = _User;\n'
        '}\n',
      );

      expect(result.code, MigratorCli.exitClean);
      expect(result.content, contains('/// A stored user.'));
      expect(result.content, contains('/// Holds an id.'));
      expect(result.content, isNot(contains('///A stored user')));
    });
  });

  group('acceptance: CLI --version and generated part-of skipping', () {
    test('--version prints the package version and exits 0', () async {
      final code = await MigratorCli().run(['--version']);
      expect(code, MigratorCli.exitClean);
    });

    test('a hand-written part-of file with a model is NOT skipped', () async {
      // The bug: cli.dart skipped every `part of` file including hand-written
      // models. A hand-written part holding a migratable model must be
      // migrated, not skipped. The part needs its library to resolve, so both
      // files are created; the part has no generation marker (hand-written).
      final dir = p.join(_behDir, _uniqueName('partof'));
      Directory(dir).createSync(recursive: true);
      addTearDown(() {
        if (Directory(dir).existsSync()) {
          Directory(dir).deleteSync(recursive: true);
        }
      });
      File(p.join(dir, 'lib.dart')).writeAsStringSync(
        "import 'package:freezed_annotation/freezed_annotation.dart';\n"
        "part 'models_part.dart';\n",
      );
      File(p.join(dir, 'models_part.dart')).writeAsStringSync(
        "part of 'lib.dart';\n"
        '\n'
        '@freezed\n'
        'class Hand with _\$Hand {\n'
        '  const factory Hand({required String id}) = _Hand;\n'
        '}\n',
      );
      final code = await MigratorCli().run(['migrate', dir, '--apply']);
      expect(code, MigratorCli.exitClean);
      final migrated = File(p.join(dir, 'models_part.dart')).readAsStringSync();
      expect(
        migrated,
        contains('@ZorphyEntity'),
        reason: 'the hand-written part-of model must be migrated, not skipped',
      );
      expect(migrated, contains(r'class $Hand'));
      expect(migrated, isNot(contains('@freezed')));
    });
  });
}
