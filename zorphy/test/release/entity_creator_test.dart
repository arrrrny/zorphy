import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

import '../support/unclaimed_path.dart';

/// The zorphy package root, located by upward search rather than a relative
/// `Directory.current.parent` lookup. Under `dart test`, `Platform.script` is
/// a compiled kernel dill, not the source file, so the process CWD (the runner
/// sets it to the package root, and no test mutates it any more) is the
/// primary seed; the script parent is a fallback for direct `dart run`. Both
/// walk up to `pubspec.yaml` + `lib/zorphy.dart`.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          File('${dir.path}/lib/zorphy.dart').existsSync()) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate the zorphy package root');
}

void main() {
  // Every EntityCreator below is pinned to a throwaway dir. A mutant that
  // breaks the `dryRun` guard would otherwise write real files into the
  // package's own lib/src/domain tree during a mutation sweep.
  late final Directory sandbox;
  late final String sandboxPath;

  setUpAll(() {
    sandbox = Directory.systemTemp.createTempSync('zc68');
    sandboxPath = sandbox.path;
  });

  tearDownAll(() {
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  group('EntityCreator.packageRelativeOutputDir', () {
    test('a relative dir passes through unchanged', () {
      expect(
        EntityCreator.packageRelativeOutputDir('lib/src/domain/entities'),
        'lib/src/domain/entities',
      );
    });

    test('a null dir falls back to the default entities path', () {
      expect(
        EntityCreator.packageRelativeOutputDir(null),
        'lib/src/domain/entities',
      );
    });

    test('backslashes are normalised to forward slashes', () {
      expect(
        EntityCreator.packageRelativeOutputDir(r'lib\src\domain'),
        'lib/src/domain',
      );
    });

    test('a windows drive path passes through unchanged', () {
      expect(
        EntityCreator.packageRelativeOutputDir(r'C:\work\myapp\pubspec.yaml'),
        'C:/work/myapp/pubspec.yaml',
      );
    });

    test('an absolute dir under a package root is rebased onto it', () {
      final root = Directory.systemTemp.createTempSync('zc68');
      File('${root.path}/pubspec.yaml').writeAsStringSync('name: x');
      final out = EntityCreator.packageRelativeOutputDir(
        '${root.path}/domain/entities',
      );
      expect(out, 'domain/entities');
      root.deleteSync(recursive: true);
    });

    test('the package root itself yields an empty relative dir', () {
      final root = Directory.systemTemp.createTempSync('zc68');
      File('${root.path}/pubspec.yaml').writeAsStringSync('name: x');
      final out = EntityCreator.packageRelativeOutputDir(root.path);
      expect(out, '');
      root.deleteSync(recursive: true);
    });

    test('an unclaimed absolute path falls back to the last lib segment', () {
      final out = EntityCreator.packageRelativeOutputDir(
        unclaimedPath('lib/app/domain'),
      );
      expect(out, 'lib/app/domain');
    });

    test('an unclaimed absolute path with no lib segment yields empty', () {
      final out = EntityCreator.packageRelativeOutputDir(unclaimedPath('a/b'));
      expect(out, '');
    });
  });

  group('EntityCreator.create validation (dryRun)', () {
    test('an intent without replaySafe fails with a typed error', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'X',
          archetype: ZorphyArchetype.intent,
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('replaySafe'));
      expect(r.stackTrace, isNotNull);
    });

    test('an intent with replaySafe succeeds', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'X',
          archetype: ZorphyArchetype.intent,
          replaySafe: true,
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.className, 'X');
    });

    test('an entity with an invalid principal key fails', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(name: 'X', principalKey: 'not valid', dryRun: true),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid principal key'));
    });

    test('a union with no variants fails', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(name: 'X', archetype: ZorphyArchetype.union, dryRun: true),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('at least one --variant'));
    });

    test(
      'a union variant whose class name is not an identifier fails',
      () async {
        final r = await EntityCreator(baseOutputDir: sandboxPath).create(
          EntityConfig(
            name: 'X',
            archetype: ZorphyArchetype.union,
            variants: const [UnionVariantDefinition(name: '123abc')],
            dryRun: true,
          ),
        );
        expect(r.isSuccess, isFalse);
        expect(r.error, contains('Invalid union variant name'));
      },
    );

    test('a variant whose factory name is a reserved word fails', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          variants: const [UnionVariantDefinition(name: 'default')],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid union variant factory name'));
    });

    test('a variant colliding with the union root name fails', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          variants: const [UnionVariantDefinition(name: 'result')],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Duplicate union variant'));
    });

    test('a valid union with distinct variants succeeds', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          variants: const [
            UnionVariantDefinition(name: 'ok'),
            UnionVariantDefinition(name: 'error'),
          ],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.content, isNotEmpty);
    });

    test('a dry run writes nothing to disk', () async {
      final dir = Directory.systemTemp.createTempSync('zc68');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final r = await EntityCreator(baseOutputDir: dir.path)
          .create(EntityConfig(name: 'Widget', dryRun: true));
      expect(r.isSuccess, isTrue);
      expect(Directory(dir.path).listSync(), isEmpty);
    });

    test('fields are normalised and reported on the result', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Order',
          fields: const [FieldDefinition(name: 'id', type: 'String')],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.fields.single.name, 'id');
      expect(r.imports, isNotNull);
    });
  });

  group('EntityCreator.createEnum value parsing (dryRun)', () {
    test('a plain value is both member and wire', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
        EnumConfig(name: 'Status', values: const ['active'], dryRun: true),
      );
      expect(r.isSuccess, isTrue);
      expect(r.enumName, 'Status');
      expect(r.content, contains('active'));
      expect(r.content, isNot(contains('JsonValue')));
    });

    test(
      'member:wire emits the member without a JsonValue annotation',
      () async {
        final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
          EnumConfig(
            name: 'Status',
            values: const ['Active:active'],
            dryRun: true,
          ),
        );
        expect(r.isSuccess, isTrue);
        expect(r.content, contains('Active'));
        expect(r.content, isNot(contains('JsonValue')));
        expect(r.content, isNot(contains('json_annotation')));
      },
    );

    test('all-pairs equal emits no JsonValue import or annotation', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
        EnumConfig(
          name: 'Status',
          values: const ['active', 'pending'],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.content, isNot(contains('JsonValue')));
      expect(r.content, isNot(contains('json_annotation')));
      expect(r.content, contains('active, pending'));
    });

    test(
      'any unequal pair emits no JsonValue and no json_annotation import',
      () async {
        final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
          EnumConfig(
            name: 'Status',
            values: const ['Active:active', 'Pending:pending'],
            dryRun: true,
          ),
        );
        expect(r.isSuccess, isTrue);
        // Count, don't just `contains` — a mutant emitting the import or
        // annotation must be killed.
        expect(
          RegExp(r'package:json_annotation/json_annotation\.dart')
              .allMatches(r.content)
              .length,
          0,
        );
        expect(RegExp(r'JsonValue').allMatches(r.content).length, 0);
        expect(r.content, contains('Active'));
        expect(r.content, contains('Pending'));
      },
    );

    test('an empty wire value falls back to the member name', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
        EnumConfig(name: 'Status', values: const ['Active:'], dryRun: true),
      );
      expect(r.isSuccess, isTrue);
      expect(r.content, isNot(contains('JsonValue')));
    });

    test('blank values are skipped', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
        EnumConfig(
          name: 'Status',
          values: const ['a', '   ', 'b'],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isTrue);
      // A surviving blank would trim to '', fail the identifier check, and
      // escape to a `_` member carrying `@JsonValue('')` — so the absence of
      // any JsonValue annotation is what actually pins the skip guard.
      expect(r.content, isNot(contains('JsonValue')));
      expect(r.content, contains('a'));
      expect(r.content, contains('b'));
    });

    test(
      'a reserved word member is escaped with a trailing underscore',
      () async {
        final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
          EnumConfig(name: 'Status', values: const ['is'], dryRun: true),
        );
        expect(r.isSuccess, isTrue);
        expect(r.content, contains('is_'));
      },
    );

    test('a leading colon is not treated as member:wire', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).createEnum(
        EnumConfig(name: 'Status', values: const [':weird'], dryRun: true),
      );
      expect(r.created, isFalse);
      expect(r.error, isNotNull);
      expect(r.stackTrace, isNotNull);
    });

    test('an enum dry run writes nothing to disk', () async {
      final dir = Directory.systemTemp.createTempSync('zc68');
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final r = await EntityCreator(baseOutputDir: dir.path).createEnum(
        EnumConfig(name: 'Status', values: const ['a'], dryRun: true),
      );
      expect(r.isSuccess, isTrue);
      expect(Directory(dir.path).listSync(), isEmpty);
    });

    test('a real run writes the enum file and a barrel', () async {
      final out = '$sandboxPath/realenum';
      final r = await EntityCreator(baseOutputDir: out).createEnum(
        EnumConfig(
          name: 'Colour',
          values: const ['Red:crimson'],
          outputDir: out,
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(r.enumName, 'Colour');
      final barrel = File('$out/enums/index.dart');
      expect(barrel.existsSync(), isTrue);
      expect(barrel.readAsStringSync(), contains('colour.dart'));
    });

    test('an empty value list still emits an enum', () async {
      final r = await EntityCreator(
        baseOutputDir: sandboxPath,
      ).createEnum(EnumConfig(name: 'Empty', values: const [], dryRun: true));
      expect(r.isSuccess, isTrue);
      expect(r.content, contains('Empty'));
    });
  });

  group('EntityCreator identifier and casing rules', () {
    test('an empty principal key is rejected', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'X', principalKey: '', dryRun: true));
      expect(r.isSuccess, isFalse);
      // #843 split the two failures apart: an EMPTY key is not a malformed
      // identifier, it is a missing decision, so it names the flag that would
      // supply one. A malformed component still says `Invalid principal key`,
      // which the two tests below pin.
      expect(r.error, contains('needs at least one principal key field'));
      expect(r.error, contains('--principal-key'));
    });

    test('a principal key starting with a digit is rejected', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'X', principalKey: '1abc', dryRun: true));
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid principal key'));
    });

    test('a leading-underscore principal key is accepted', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'X', principalKey: '_id', dryRun: true));
      expect(r.isSuccess, isTrue);
    });

    test('a union variant name that is a reserved word is rejected', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          variants: const [UnionVariantDefinition(name: 'class')],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid union variant factory name'));
    });

    test(
      'a union variant whose factory name is a reserved word is rejected',
      () async {
        final r = await EntityCreator(baseOutputDir: sandboxPath).create(
          EntityConfig(
            name: 'Result',
            archetype: ZorphyArchetype.union,
            variants: const [UnionVariantDefinition(name: 'new')],
            dryRun: true,
          ),
        );
        expect(r.isSuccess, isFalse);
        expect(r.error, contains('Invalid union variant factory name'));
      },
    );

    test('a union with two variants of the same name is rejected', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath).create(
        EntityConfig(
          name: 'Result',
          archetype: ZorphyArchetype.union,
          variants: const [
            UnionVariantDefinition(name: 'same'),
            UnionVariantDefinition(name: 'same'),
          ],
          dryRun: true,
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Duplicate union variant'));
    });

    test('a name with separators is pascal-cased for the result', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: r'$user-profile', dryRun: true));
      expect(r.isSuccess, isTrue);
      expect(r.className, 'UserProfile');
    });

    test('the file path uses the snake-cased name', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'UserProfile', dryRun: true));
      expect(r.filePath, endsWith('user_profile/user_profile.dart'));
    });
  });

  group('EntityCreator.generateInlineSubtypes', () {
    test('dollar-prefixed subtype names are cleaned', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateInlineSubtypes(
            EntityConfig(
              name: 'Result',
              isSealed: true,
              explicitSubtypes: const [r'$Ok', r'$Err'],
            ),
            const {},
          );
      expect(r, hasLength(2));
      expect(r.first.className, 'Ok');
      expect(r.first.filePath, isEmpty);
      expect(r.first.content, isNotEmpty);
    });

    test('a non-sealed parent is forwarded', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateInlineSubtypes(
            EntityConfig(name: 'Base', explicitSubtypes: const ['Kid']),
            const {},
          );
      expect(r.single.className, 'Kid');
    });
  });

  group('EntityCreator.generateSubtypeFiles', () {
    test('a name:wireValue subtype splits at the first colon only', () async {
      final parent = EntityConfig(
        name: 'Product',
        isSealed: true,
        outputDir: sandboxPath,
        dryRun: true,
        explicitSubtypes: const ['Product:urn:product'],
      );
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateSubtypeFiles(parent, const {});
      expect(r, hasLength(1));
      expect(r.first.className, 'Product');
      expect(r.first.isSuccess, isTrue);
    });

    test('a dollar-prefixed plain subtype name is cleaned', () async {
      final parent = EntityConfig(
        name: 'Base',
        isSealed: true,
        outputDir: sandboxPath,
        dryRun: true,
        explicitSubtypes: const [r'$Kid'],
      );
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateSubtypeFiles(parent, const {});
      expect(r.single.className, 'Kid');
    });

    test('a dry run writes no subtype files', () async {
      final out = '$sandboxPath/subdry';
      final parent = EntityConfig(
        name: 'Base',
        isSealed: true,
        outputDir: out,
        dryRun: true,
        explicitSubtypes: const ['Kid'],
      );
      await EntityCreator(baseOutputDir: out)
          .generateSubtypeFiles(parent, const {});
      expect(Directory(out).existsSync(), isFalse);
    });

    test(
      'a real run writes subtype files and dryRun false is forwarded',
      () async {
        final out = '$sandboxPath/subreal';
        Directory(out).createSync(recursive: true);
        final parent = EntityConfig(
          name: 'Base',
          isSealed: true,
          outputDir: out,
          explicitSubtypes: const ['Kid'],
        );
        final r = await EntityCreator(baseOutputDir: out)
            .generateSubtypeFiles(parent, const {});
        expect(r.single.isSuccess, isTrue);
        expect(Directory('$out/kid').existsSync(), isTrue);
      },
    );
  });

  group('EntityCreator.addFields', () {
    test('a missing entity yields a typed failure', () async {
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .addFields('Nope', const [FieldDefinition(name: 'a', type: 'A')]);
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Entity not found'));
      expect(r.created, isFalse);
      expect(r.className, isEmpty);
    });

    test('a dry run merges fields without writing', () async {
      final out = '$sandboxPath/af1';
      final dir = Directory('$out/widget');
      dir.createSync(recursive: true);
      File('${dir.path}/widget.dart').writeAsStringSync(
        'abstract class \$Widget {\n'
        '  String get name;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'widget',
        const [FieldDefinition(name: 'size', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isTrue);
      expect(r.className, 'Widget');
      expect(r.fields.single.name, 'size');
      expect(r.content, contains('size'));
      expect(
        File('${dir.path}/widget.dart').readAsStringSync(),
        isNot(contains('size')),
      );
    });

    test('a real run writes the merged file', () async {
      final out = '$sandboxPath/af2';
      final dir = Directory('$out/gadget');
      dir.createSync(recursive: true);
      File('${dir.path}/gadget.dart').writeAsStringSync(
        'abstract class \$Gadget {\n'
        '  String get name;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'gadget',
        const [FieldDefinition(name: 'weight', type: 'int')],
      );
      expect(r.isSuccess, isTrue);
      expect(
        File('${dir.path}/gadget.dart').readAsStringSync(),
        contains('weight'),
      );
    });

    test('an empty field list returns the content unchanged', () async {
      final out = '$sandboxPath/af3';
      final dir = Directory('$out/thing');
      dir.createSync(recursive: true);
      File('${dir.path}/thing.dart').writeAsStringSync(
        'abstract class \$Thing {\n'
        '  String get name;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out)
          .addFields('thing', const [], dryRun: true);
      expect(r.isSuccess, isTrue);
      expect(r.content, isNot(contains('FieldDefinition')));
    });

    test('a class with no getter inserts after the open brace', () async {
      final out = '$sandboxPath/af4';
      final dir = Directory('$out/bare');
      dir.createSync(recursive: true);
      File('${dir.path}/bare.dart').writeAsStringSync(
        'abstract class \$Bare {\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'bare',
        const [FieldDefinition(name: 'x', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isTrue);
      expect(r.content, contains('x'));
    });

    test('an unmatched class yields a typed failure', () async {
      final out = '$sandboxPath/af5';
      final dir = Directory('$out/other');
      dir.createSync(recursive: true);
      File('${dir.path}/other.dart').writeAsStringSync('class Other {}\n');
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'other',
        const [FieldDefinition(name: 'x', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Could not find class definition'));
    });

    test('a name needing formatting is normalised', () async {
      final out = '$sandboxPath/af6';
      final dir = Directory('$out/user_profile');
      dir.createSync(recursive: true);
      File('${dir.path}/user_profile.dart').writeAsStringSync(
        'abstract class \$UserProfile {\n'
        '  String get name;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        r'$user-profile',
        const [FieldDefinition(name: 'age', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isTrue);
      expect(r.className, 'UserProfile');
      expect(r.content, contains('age'));
    });

    test('a class with an extends clause is still matched', () async {
      final out = '$sandboxPath/af7';
      final dir = Directory('$out/admin');
      dir.createSync(recursive: true);
      File('${dir.path}/admin.dart').writeAsStringSync(
        'abstract class \$Admin implements \$User {\n'
        '  String get role;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'admin',
        const [FieldDefinition(name: 'level', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isTrue);
      expect(r.content, contains('level'));
    });
  });

  group('EntityCreator.create with subtypes', () {
    test(
      'generateSubtypes writes subtype files for explicit subtypes',
      () async {
        final out = '$sandboxPath/cs1';
        Directory(out).createSync(recursive: true);
        final r = await EntityCreator(baseOutputDir: out).create(
          EntityConfig(
            name: 'Shape',
            isSealed: true,
            outputDir: out,
            generateSubtypes: true,
            explicitSubtypes: const ['Circle'],
            variants: const [UnionVariantDefinition(name: 'circle')],
          ),
        );
        expect(r.error, isNull);
        expect(r.isSuccess, isTrue);
        expect(Directory('$out/circle').existsSync(), isTrue);
      },
    );

    test('generateSubtypes with no explicit subtypes writes none', () async {
      final out = '$sandboxPath/cs2';
      Directory(out).createSync(recursive: true);
      final r = await EntityCreator(baseOutputDir: out).create(
        EntityConfig(
          name: 'Solo',
          isSealed: true,
          outputDir: out,
          generateSubtypes: true,
          explicitSubtypes: const [],
          variants: const [UnionVariantDefinition(name: 'only')],
        ),
      );
      expect(r.isSuccess, isTrue);
    });
  });

  group('EntityCreator mutation kill-set pins (specs/440 row 68)', () {
    test('default baseOutputDir is the canonical entities path (L31)', () {
      // Each `/` in the default literal is a div mutant; the exact string
      // pins all three.
      expect(EntityCreator().baseOutputDir, 'lib/src/domain/entities');
    });

    test('a mid-alphabet drive letter is a windows path (L48)', () {
      // `C` is neither A nor Z: the `A+Z`/`a+z` regex mutants drop the range,
      // so a mid-alphabet drive must still be detected as absolute.
      expect(
        EntityCreator.packageRelativeOutputDir(r'C:\work\myapp'),
        'C:/work/myapp',
      );
    });

    test('an unnormalized drive path is normalized, not returned raw (L48 A-Z)', () {
      // The `A-Z` -> `A+Z` mutant fails to see `C:` as a drive, so it takes the
      // early `return path` and yields the RAW `C://work//myapp`; the original
      // proceeds and normalizes to `C:/work/myapp`.
      expect(
        EntityCreator.packageRelativeOutputDir('C://work//myapp'),
        'C:/work/myapp',
      );
    });

    test('a lowercase drive path is normalized too (L48 a-z)', () {
      // The `a-z` -> `a+z` mutant misses a lowercase drive; same raw-vs-
      // normalized distinction as the uppercase pin.
      expect(
        EntityCreator.packageRelativeOutputDir('c://work//myapp'),
        'c:/work/myapp',
      );
    });

    test('a lib segment at index 0 is kept (L65)', () {
      // `>= 0` vs `> 0`: a path whose FIRST segment is `lib` must rebase to
      // `lib/...`, not fall through to empty.
      final out = EntityCreator.packageRelativeOutputDir(
        unclaimedPath('lib/x'),
      );
      expect(out, 'lib/x');
    });

    test('generateSubtypes false skips subtype files (L123)', () async {
      final out = '$sandboxPath/cs3';
      Directory(out).createSync(recursive: true);
      final r = await EntityCreator(baseOutputDir: out).create(
        EntityConfig(
          name: 'Shape',
          isSealed: true,
          outputDir: out,
          generateSubtypes: false,
          explicitSubtypes: const ['Circle'],
          variants: const [UnionVariantDefinition(name: 'circle')],
        ),
      );
      expect(r.isSuccess, isTrue);
      expect(Directory('$out/circle').existsSync(), isFalse);
    });

    test('enum file carries the generated header (L183)', () async {
      final out = '$sandboxPath/ehdr';
      final r = await EntityCreator(baseOutputDir: out).createEnum(
        EnumConfig(name: 'Color', outputDir: out, values: const ['red']),
      );
      expect(r.isSuccess, isTrue);
      final file = File(p.join(out, 'enums', 'color.dart'));
      expect(file.existsSync(), isTrue);
      expect(file.readAsStringSync(), contains('Auto-generated by Zorphy'));
    });

    test('a multi-dollar subtype name strips all dollars (L355)', () async {
      final parent = EntityConfig(
        name: 'Base',
        isSealed: true,
        outputDir: sandboxPath,
        dryRun: true,
        explicitSubtypes: const [r'$$Kid'],
      );
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateSubtypeFiles(parent, const {});
      expect(r.single.className, 'Kid');
    });

    test('the subtype className is the text before the colon (L358)', () async {
      final parent = EntityConfig(
        name: 'Mode',
        isSealed: true,
        outputDir: sandboxPath,
        dryRun: true,
        explicitSubtypes: const ['Fast:TURBO'],
      );
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateSubtypeFiles(parent, const {});
      expect(r.single.isSuccess, isTrue);
      // The className is the text BEFORE the colon; a `separator - 1` mutant
      // would fold the colon into the name.
      expect(r.single.className, 'Fast');
    });

    test('subtype imports name the parent, not the subtype (L375)', () async {
      final parent = EntityConfig(
        name: 'Base',
        isSealed: true,
        outputDir: sandboxPath,
        dryRun: true,
        explicitSubtypes: const ['Kid'],
      );
      final r = await EntityCreator(baseOutputDir: sandboxPath)
          .generateSubtypeFiles(parent, const {});
      // The generated subtype imports the PARENT library; an arg-swap mutant
      // would name the subtype instead.
      expect(r.single.content, contains("import '../base/base.dart';"));
    });

    test('addFields inserts after the last getter (L461)', () async {
      final out = '$sandboxPath/afg';
      final dir = Directory('$out/holder');
      dir.createSync(recursive: true);
      File('${dir.path}/holder.dart').writeAsStringSync(
        'abstract class \$Holder {\n'
        '  String get name;\n'
        '}\n',
      );
      final r = await EntityCreator(baseOutputDir: out).addFields(
        'holder',
        const [FieldDefinition(name: 'extra', type: 'int')],
        dryRun: true,
      );
      expect(r.isSuccess, isTrue);
      // The getter line must precede the inserted field.
      final nameIdx = r.content.indexOf('get name;');
      final extraIdx = r.content.indexOf('extra');
      expect(nameIdx, isNonNegative);
      expect(extraIdx, greaterThan(nameIdx));
    });

    test(
      'addFields no-getter insert is right after the brace (L467)',
      () async {
        final out = '$sandboxPath/afb';
        final dir = Directory('$out/bare2');
        dir.createSync(recursive: true);
        File('${dir.path}/bare2.dart').writeAsStringSync(
          'abstract class \$Bare2 {\n'
          '}\n',
        );
        final r = await EntityCreator(baseOutputDir: out).addFields(
          'bare2',
          const [FieldDefinition(name: 'y', type: 'int')],
          dryRun: true,
        );
        expect(r.isSuccess, isTrue);
        final braceIdx = r.content.indexOf('{');
        final yIdx = r.content.indexOf('y');
        expect(yIdx, greaterThan(braceIdx));
        // No field text may appear before the opening brace.
        expect(r.content.substring(0, braceIdx), isNot(contains(' y')));
      },
    );

    test('an interior digit and uppercase are valid (L569)', () async {
      // `a1` has an interior digit; `aB` has an interior uppercase — the
      // `0+9`/`A+Z` regex mutants reject both.
      final r1 = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'X', principalKey: 'a1', dryRun: true));
      expect(r1.isSuccess, isTrue);
      final r2 = await EntityCreator(baseOutputDir: sandboxPath)
          .create(EntityConfig(name: 'Y', principalKey: 'aB', dryRun: true));
      expect(r2.isSuccess, isTrue);
    });

    test(
      'addFields no-getter class with a nested brace inserts after it (L472)',
      () async {
        final out = '$sandboxPath/afnest';
        final dir = Directory('$out/nest');
        dir.createSync(recursive: true);
        File('${dir.path}/nest.dart').writeAsStringSync(
          'abstract class \$Nest {\n'
          '  static const m = <String, int>{};\n'
          '}\n',
        );
        final r = await EntityCreator(baseOutputDir: out).addFields(
          'nest',
          const [FieldDefinition(name: 'zz', type: 'int')],
          dryRun: true,
        );
        expect(r.isSuccess, isTrue);
        // Append behavior (criterion 1): the new field is the LAST member,
        // after the static field and its map literal — not inserted inside
        // the nested brace and not before the existing member. The old
        // regex prepended here; the cli field_helpers_test pins this
        // corrected append (and the test name says "inserts after it").
        final classBrace = r.content.indexOf('{');
        final mapBrace = r.content.indexOf(
          '{',
          r.content.indexOf('<String, int>'),
        );
        final zz = r.content.indexOf('zz');
        expect(mapBrace, isNonNegative);
        expect(zz, greaterThan(classBrace)); // inside the class, after `{`
        expect(zz, greaterThan(mapBrace)); // append: after the static field
        // The existing static field is intact (not clobbered or split by
        // the insertion).
        expect(r.content, contains('static const m = <String, int>{};'));
        expect(r.content.trim().endsWith('int get zz;\n}'), isTrue);
      },
    );

    test(
      'subtype imports are driven by the subtype fields (L380 fields)',
      () async {
        final parent = EntityConfig(
          name: 'Base',
          isSealed: true,
          outputDir: sandboxPath,
          dryRun: true,
          explicitSubtypes: const ['Kid'],
        );
        final r = await EntityCreator(baseOutputDir: sandboxPath)
            .generateSubtypeFiles(parent, {
              'Kid': const [FieldDefinition(name: 'role', type: 'Role')],
            });
        expect(r.single.isSuccess, isTrue);
        // An unknown non-external field type triggers the enums barrel import;
        // dropping the `fields` argument yields no imports at all.
        expect(r.single.content, contains("import '../enums/index.dart';"));
      },
    );

    test(
      'a self-typed subtype field is skipped, not imported (L380 className)',
      () async {
        final parent = EntityConfig(
          name: 'Base',
          isSealed: true,
          outputDir: sandboxPath,
          dryRun: true,
          explicitSubtypes: const ['Kid'],
        );
        final r = await EntityCreator(baseOutputDir: sandboxPath)
            .generateSubtypeFiles(parent, {
              'Kid': const [FieldDefinition(name: 'self', type: 'Kid')],
            });
        expect(r.single.isSuccess, isTrue);
        // `cleanTypeRef == className` skips the self-reference; dropping the
        // `className` argument (empty) would instead flag it for the enums import.
        expect(
          r.single.content,
          isNot(contains("import '../enums/index.dart';")),
        );
      },
    );
  });

  group('the annotation import surface (issue #1418 follow-ups)', () {
    /// Writes a throwaway package rooted at [root] with the given locked
    /// zuraffa_core version and a lib/src/domain/entities output dir.
    void writePackage(String root, String coreVersion) {
      Directory(root).createSync(recursive: true);
      File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: test_pkg\n');
      File(p.join(root, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "$coreVersion"
''');
      Directory(p.join(root, 'lib/src/domain/entities'))
          .createSync(recursive: true);
    }

    test('a relative output dir resolves the package root above the cwd', () async {
      final root = Directory.systemTemp.createTempSync('zc68rel_');
      addTearDown(() => root.deleteSync(recursive: true));
      writePackage(root.path, '8.0.0-dev.68');

      // The bug: with the cwd inside the package (lib) and a relative output,
      // the parent walk stopped at "." and never saw the root lock, so the
      // gate kept the redundant direct annotation import. Reproduce that exact
      // scenario in a CHILD whose cwd is root/lib (via workingDirectory), so
      // the process-global CWD is never mutated or leaked into concurrent
      // files — the defect this test used to carry.
      final pkgConfig = '${_packageRoot().path}/.dart_tool/package_config.json';
      final runner = File('${root.path}/runner.dart');
      runner.writeAsStringSync('''
import 'dart:io';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

Future<void> main() async {
  final creator = EntityCreator(baseOutputDir: 'src/domain/entities');
  final r = await creator.create(
    EntityConfig(
      name: 'CartLine',
      archetype: ZorphyArchetype.entity,
      fields: [FieldDefinition(name: 'id', type: 'String')],
    ),
  );
  if (!r.isSuccess) {
    stderr.writeln(r.error);
    exit(1);
  }
}
''');
      final result = await Process.run('dart', [
        '--packages=$pkgConfig',
        runner.path,
      ], workingDirectory: p.join(root.path, 'lib'));
      expect(
        result.exitCode,
        0,
        reason: 'exitCode=${result.exitCode} stderr=${result.stderr}',
      );
      final source = File(
        p.join(root.path, 'lib/src/domain/entities/cart_line/cart_line.dart'),
      ).readAsStringSync();
      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
        reason: 'the package root above the cwd must drive the umbrella import',
      );
      expect(
        source,
        isNot(
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        ),
      );
    });

    test(
      'the gate reads the effective output package lock, not baseOutputDir',
      () async {
        final root = Directory.systemTemp.createTempSync('zc68eff_');
        addTearDown(() => root.deleteSync(recursive: true));
        writePackage(p.join(root.path, 'base'), '8.0.0-dev.67');
        writePackage(p.join(root.path, 'out'), '8.0.0-dev.68');

        final creator = EntityCreator(
          baseOutputDir: p.join(root.path, 'base/lib/src/domain/entities'),
        );
        final r = await creator.create(
          EntityConfig(
            name: 'CartLine',
            archetype: ZorphyArchetype.entity,
            fields: [FieldDefinition(name: 'id', type: 'String')],
            outputDir: p.join(root.path, 'out/lib/src/domain/entities'),
          ),
        );
        expect(r.isSuccess, isTrue, reason: r.error);
        final source = File(
          p.join(
            root.path,
            'out/lib/src/domain/entities/cart_line/cart_line.dart',
          ),
        ).readAsStringSync();
        expect(
          source,
          contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
          reason: 'the effective output package (dev.68) owns the scaffold',
        );
        expect(
          source,
          isNot(
            contains(
              "import 'package:zorphy_annotation/zorphy_annotation.dart';",
            ),
          ),
        );
      },
    );
  });
}
