import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// Pair for `zorphy/lib/src/cli/entity_creator.dart` (test pairing rule 9).
///
/// Covers the `EntityCreator` wiring the AST `add-field` rewrite touched, and
/// the issue #1456 mutation commands `removeField` / `addVariant` / `addIndex`.
void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('zorphy_ec_');
  });

  tearDown(() async {
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  /// An entity source: `abstract class $ClassName { <members> }` with a real
  /// `$` prefix on the class name (the `$` is added here, so fixtures never
  /// rely on interpolation).
  String entitySrc(String className, String members) =>
      'abstract class \$$className {\n$members\n}\n';

  String writeEntity(String className, String body) {
    final snake = className[0].toLowerCase() + className.substring(1);
    final dir = Directory('${tmp.path}/lib/src/domain/entities/$snake');
    dir.createSync(recursive: true);
    final file = File('${dir.path}/$snake.dart');
    file.writeAsStringSync(body);
    return file.path;
  }

  /// Writes a multi-class library (several top-level classes) at the named
  /// entity's path, for the targeting tests.
  String writeMultiClassAt(String className, String content) {
    final snake = className[0].toLowerCase() + className.substring(1);
    final dir = Directory('${tmp.path}/lib/src/domain/entities/$snake');
    dir.createSync(recursive: true);
    final file = File('${dir.path}/$snake.dart');
    file.writeAsStringSync(content);
    return file.path;
  }

  EntityCreator creator() =>
      EntityCreator(baseOutputDir: '${tmp.path}/lib/src/domain/entities');

  /// Writes an umbrella package [name] declaring [classes] under [root] and
  /// wires it into [root]'s package config — the fixture for the criterion-4
  /// pubspec config-hook test (a non-default umbrella the resolver must scan).
  void writeUmbrellaPackage(String root, String name, List<String> classes) {
    final libDir = Directory('$root/$name/lib')..createSync(recursive: true);
    final body = StringBuffer();
    for (final c in classes) {
      body.writeln('class $c {');
      body.writeln('  const $c();');
      body.writeln('}');
    }
    File('${libDir.path}/$name.dart').writeAsStringSync(body.toString());
    final dotTool = Directory('$root/.dart_tool')..createSync(recursive: true);
    File('${dotTool.path}/package_config.json').writeAsStringSync('''
{
  "packages": [
    {
      "name": "$name",
      "rootUri": "../$name",
      "packageUri": "lib/",
      "languageVersion": "2.12"
    }
  ]
}
''');
  }

  group('add-field wiring', () {
    test(
      'addFields surfaces the imports it added on EntityResult.imports',
      () async {
        writeEntity('Bar', entitySrc('Bar', 'String get id;'));
        final file = writeEntity('Foo', entitySrc('Foo', 'String get id;'));

        final result = await creator().addFields('Foo', [
          const FieldDefinition(name: 'bar', type: r'$Bar'),
        ]);

        expect(result.isSuccess, isTrue, reason: result.error);
        expect(result.imports, contains("import '../bar/bar.dart';"));
        expect(
          File(file).readAsStringSync(),
          contains("import '../bar/bar.dart';"),
        );
      },
    );

    test('addFields dryRun writes nothing but still reports imports', () async {
      writeEntity('Bar', entitySrc('Bar', 'String get id;'));
      final file = writeEntity('Foo', entitySrc('Foo', 'String get id;'));
      final before = File(file).readAsStringSync();

      final result = await creator().addFields('Foo', [
        const FieldDefinition(name: 'bar', type: r'$Bar'),
      ], dryRun: true);

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(File(file).readAsStringSync(), before);
      expect(result.imports, contains("import '../bar/bar.dart';"));
    });

    test('a missing entity fails cleanly', () async {
      final result = await creator().addFields('Ghost', [
        const FieldDefinition(name: 'x', type: 'String'),
      ]);
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('not found'));
    });

    test('create emits a scaffold and reports its file', () async {
      final result = await creator().create(
        const EntityConfig(
          name: 'Solo',
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
      );
      expect(result.isSuccess, isTrue, reason: result.error);
      expect(result.filePath, endsWith('solo.dart'));
    });
  });

  group('issue #1558 — reject "/" and ".." in entity name and explicitSubtypes', () {
    // `_validateConfig` runs before any write, so a clean rejection here means
    // nothing reached the filesystem — the traversal never lands outside the
    // output root.
    test('an entity name containing "/" is rejected', () async {
      final r = await creator().create(
        const EntityConfig(
          name: 'a/b',
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid entity name'));
    });

    test('an entity name containing ".." is rejected', () async {
      final r = await creator().create(
        const EntityConfig(
          name: '../../../../escape_probe',
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid entity name'));
    });

    test('an explicitSubtype containing ".." is rejected', () async {
      final r = await creator().create(
        const EntityConfig(
          name: 'Parent',
          explicitSubtypes: ['../../../../escape_sub'],
          generateSubtypes: true,
          fields: [FieldDefinition(name: 'id', type: 'String')],
        ),
      );
      expect(r.isSuccess, isFalse);
      expect(r.error, contains('Invalid subtype name'));
    });

    test(
      'a dashed name still formats and creates (no over-rejection)',
      () async {
        final r = await creator().create(
          const EntityConfig(
            name: 'my-class',
            fields: [FieldDefinition(name: 'id', type: 'String')],
          ),
        );
        expect(r.isSuccess, isTrue, reason: r.error);
        expect(r.filePath, endsWith('my_class.dart'));
      },
    );
  });

  group('remove-field (issue #1456)', () {
    test('removes the field and prunes the now-unused sibling import', () async {
      writeEntity('Bar', entitySrc('Bar', 'String get id;'));
      final foo = writeEntity(
        'Foo',
        '// header\n'
            'import "package:zorphy_annotation/zorphy_annotation.dart";\n'
            'import "../bar/bar.dart";\n'
            'part "foo.zorphy.dart";\n'
            '/// Foo entity\n'
            '@ZorphyEntity(principalKey: #id)\n'
            '${entitySrc('Foo', 'String get id;\n  \$Bar get bar;')}',
      );

      final result = await creator().removeField('Foo', 'bar');

      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(foo).readAsStringSync();
      expect(updated, isNot(contains('\$Bar get bar')));
      expect(updated, contains('String get id;'));
      // The now-unused sibling import is pruned; the annotation import is kept.
      expect(updated, isNot(contains('../bar/bar.dart')));
      expect(
        updated,
        contains("package:zorphy_annotation/zorphy_annotation.dart"),
      );
      expect(parseString(content: updated).errors, isEmpty);
    });

    test('removes from the NAMED class in a multi-class file', () async {
      writeEntity('Bar', entitySrc('Bar', 'String get id;'));
      final path = writeMultiClassAt(
        'Foo',
        '// header\n'
            'import "package:zorphy_annotation/zorphy_annotation.dart";\n'
            'part "both.zorphy.dart";\n'
            '${entitySrc('Foo', 'String get id;\n  String get fooOnly;')}\n'
            '${entitySrc('Bar', 'String get id;\n  String get barOnly;')}\n',
      );

      final result = await creator().removeField('Foo', 'fooOnly');

      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(path).readAsStringSync();
      expect(updated, isNot(contains('fooOnly')));
      expect(updated, contains('barOnly')); // $Bar untouched
    });

    test('a missing field is a clean failure and writes nothing', () async {
      final foo = writeEntity('Foo', entitySrc('Foo', 'String get id;'));
      final before = File(foo).readAsStringSync();

      final result = await creator().removeField('Foo', 'nope');

      expect(result.isSuccess, isFalse);
      expect(result.error, contains('nope'));
      expect(File(foo).readAsStringSync(), before);
    });

    test('dry-run writes nothing', () async {
      final foo = writeEntity('Foo', entitySrc('Foo', 'String get id;'));
      final before = File(foo).readAsStringSync();
      final result = await creator().removeField('Foo', 'id', dryRun: true);
      expect(result.isSuccess, isTrue, reason: result.error);
      expect(File(foo).readAsStringSync(), before);
    });
  });

  group('add-variant (issue #1456)', () {
    test('appends the variant class and its redirecting factory', () async {
      // A union with one existing variant, shaped like `create` emits it.
      writeEntity('Result', '''
// header
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class \$Result {
  factory \$Result.success({required String requestId, required String value}) = \$Success;

  String get requestId;
}

@ZorphyValue()
class \$Success implements \$Result {
  const \$Success({required this.requestId, required this.value});
  final String requestId;
  final String value;
}
''');
      final result = await creator().addVariant(
        'Result',
        UnionVariantDefinition(
          name: 'Failure',
          fields: [FieldDefinition(name: 'message', type: 'String')],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(
        '${tmp.path}/lib/src/domain/entities/result/result.dart',
      ).readAsStringSync();
      // The new factory redirects to the new variant, with merged fields.
      expect(updated, contains('factory \$Result.failure({'));
      expect(updated, contains('required String requestId'));
      expect(updated, contains('required String message'));
      expect(updated, contains('= \$Failure;'));
      // The variant class exists with the common + own fields.
      expect(updated, contains('class \$Failure implements \$Result'));
      expect(updated, contains('final String requestId;'));
      expect(updated, contains('final String message;'));
      // The original variant is untouched.
      expect(updated, contains('class \$Success implements \$Result'));
    });

    test('a duplicate variant name is a clean failure', () async {
      // A union that already has a `Success` variant: re-adding it must fail.
      writeEntity('Result', '''
// header
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class \$Result {
  factory \$Result.success({required String requestId}) = \$Success;

  String get requestId;
}

@ZorphyValue()
class \$Success implements \$Result {
  const \$Success({required this.requestId});
  final String requestId;
}
''');
      final result = await creator().addVariant(
        'Result',
        UnionVariantDefinition(name: 'Success'),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('already exists'));
    });
  });

  group('add-index (issue #1456)', () {
    test('adds a symbol index annotation with unique', () async {
      final foo = writeEntity(
        'Foo',
        entitySrc('Foo', 'String get id;\n  String get customerId;'),
      );
      final result = await creator().addIndex(
        'Foo',
        IndexDefinition.parse('customerId:unique'),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(foo).readAsStringSync();
      expect(updated, contains('@ZorphyIndex(#customerId, unique: true)'));
      expect(updated, contains('String get customerId;'));
    });

    test('adds a path index annotation', () async {
      final foo = writeEntity('Foo', entitySrc('Foo', 'String get id;'));
      final result = await creator().addIndex(
        'Foo',
        IndexDefinition.parsePaths('current.observedAtMillis'),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(foo).readAsStringSync();
      expect(
        updated,
        contains("@ZorphyIndex.path(['current.observedAtMillis'])"),
      );
    });

    test('a duplicate index is a clean failure', () async {
      final foo = writeEntity(
        'Foo',
        '@ZorphyEntity()\n@ZorphyIndex(#id)\n${entitySrc('Foo', 'String get id;')}',
      );
      final before = File(foo).readAsStringSync();
      final result = await creator().addIndex(
        'Foo',
        IndexDefinition.parse('id'),
      );

      expect(result.isSuccess, isFalse);
      expect(result.error, contains('already exists'));
      expect(File(foo).readAsStringSync(), before);
    });

    test('add-index parses a complex existing @ZorphyIndex '
        '(unique/bracketed/quoted/nested via _parseIndexAnnotation)', () async {
      // creation_helpers.dart 410-437, 452-467: the duplicate check parses
      // each existing @ZorphyIndex — unique:true/false, bracketed components
      // with #/quoted items, a quoted component outside brackets, and the
      // top-level splitter with brackets and quotes.
      final foo = writeEntity(
        'Foo',
        '@ZorphyEntity()\n'
            '@ZorphyIndex(#a, #b, unique: true)\n'
            "@ZorphyIndex.path(['x', 'y'])\n"
            '@ZorphyIndex(#c, unique: false)\n'
            '${entitySrc('Foo', 'String get a;\n  String get b;\n  String get c;\n  String get newfield;')}',
      );
      final result = await creator().addIndex(
        'Foo',
        IndexDefinition.parse('newfield'),
      );
      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(foo).readAsStringSync();
      expect(updated, contains('#newfield')); // the new index was added
      // The existing complex annotations survive the parse+re-emit.
      expect(updated, contains('unique: true'));
      expect(updated, contains('unique: false'));
      expect(updated, contains('path'));
    });
  });

  group('criterion 4 — pubspec zorphy.umbrella config hook', () {
    test('reads zorphy.umbrella from the project pubspec and scans that '
        'umbrella (end-to-end via EntityCreator.create)', () async {
      final projectRoot = tmp.path;
      File('$projectRoot/pubspec.yaml').writeAsStringSync('''
name: demo_pkg
zorphy:
  umbrella:
    package: my_core
''');
      writeUmbrellaPackage(projectRoot, 'my_core', ['MyThing']);

      final creator = EntityCreator(
        baseOutputDir: '$projectRoot/lib/src/domain/entities',
      );
      final result = await creator.create(
        EntityConfig(
          name: 'Widget',
          fields: [FieldDefinition(name: 'v', type: r'$MyThing')],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(
        result.content,
        contains("import 'package:my_core/my_core.dart';"),
      );
      expect(
        result.content,
        isNot(contains("import 'package:zuraffa_core/zuraffa_core.dart';")),
        reason:
            'The pubspec umbrella (my_core) must be the one scanned, not '
            'the default zuraffa_core.',
      );
    });

    test('without the zorphy.umbrella section a non-default \$ type is a '
        'forward reference, not wrongly umbrellaed', () async {
      final projectRoot = tmp.path;
      File('$projectRoot/pubspec.yaml').writeAsStringSync('name: demo_pkg\n');
      // my_core is installed but NOT configured as the umbrella and not
      // zuraffa_core: the default scan finds neither, so $MyThing is local.
      writeUmbrellaPackage(projectRoot, 'my_core', ['MyThing']);

      final creator = EntityCreator(
        baseOutputDir: '$projectRoot/lib/src/domain/entities',
      );
      final result = await creator.create(
        EntityConfig(
          name: 'Widget',
          fields: [FieldDefinition(name: 'v', type: r'$MyThing')],
        ),
      );

      expect(result.isSuccess, isTrue, reason: result.error);
      expect(
        result.content,
        contains("import '../my_thing/my_thing.dart';"),
        reason:
            'With no zorphy.umbrella and no zuraffa_core installed, the '
            'default must not umbrella MyThing — it is a forward reference.',
      );
      expect(
        result.content,
        isNot(contains("import 'package:my_core/my_core.dart';")),
      );
    });
  });

  group('review fixes of #1497', () {
    // #4 — factory-name uniqueness, not just the class name.
    test(
      'add-variant rejects an existing factory name even without a class',
      () async {
        writeEntity('Result', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class \$Result {
  factory \$Result.none() = \$NoContent;

  String get tag;
}

@ZorphyValue()
class \$NoContent implements \$Result {
  const \$NoContent();
  String get tag => '';
}
''');
        final result = await creator().addVariant(
          'Result',
          UnionVariantDefinition(name: 'None'),
        );
        expect(result.isSuccess, isFalse);
        expect(result.error, contains('constructor'));
      },
    );

    // #6 — empty union body gets the factory INSIDE the body.
    test('add-variant inserts the factory into an empty union body', () async {
      writeEntity('Result', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class \$Result {}
''');
      final result = await creator().addVariant(
        'Result',
        UnionVariantDefinition(
          name: 'Success',
          fields: [FieldDefinition(name: 'value', type: 'String')],
        ),
      );
      expect(result.isSuccess, isTrue, reason: result.error);
      final updated = File(
        '${tmp.path}/lib/src/domain/entities/result/result.dart',
      ).readAsStringSync();
      expect(updated, contains('factory \$Result.success('));
      expect(updated, contains('class \$Success implements \$Result'));
      expect(parseString(content: updated).errors, isEmpty);
    });

    // #9 — second-order $$Foo is a valid target; a bare class is not.
    test(
      'add-fields targets the second-order \$\$Foo archetype, not a bare class',
      () async {
        final path = writeMultiClassAt(
          'Foo',
          'abstract class \$\$Foo {\n  String get id;\n}\n',
        );
        final ok = await creator().addFields('Foo', [
          const FieldDefinition(name: 'extra', type: 'String'),
        ]);
        expect(ok.isSuccess, isTrue, reason: ok.error);
        expect(File(path).readAsStringSync(), contains('String get extra;'));

        final bare = writeMultiClassAt(
          'Bar',
          'abstract class Bar {\n  String get id;\n}\n',
        );
        final rejected = await creator().addFields('Bar', [
          const FieldDefinition(name: 'extra', type: 'String'),
        ]);
        expect(rejected.isSuccess, isFalse);
        expect(File(bare).readAsStringSync(), contains('String get id;'));
      },
    );

    // #11 — multi-variable removal removes only the requested variable.
    test(
      'remove-field removes one variable of a multi-variable declaration',
      () async {
        final path = writeEntity('Foo', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  final String a = 'a', b = 'b';
}
''');
        final r = await creator().removeField('Foo', 'a');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, contains("final String b = 'b';"));
        expect(updated, isNot(contains("final String a")));
        expect(updated, contains('String get id;'));
        expect(parseString(content: updated).errors, isEmpty);

        final path2 = writeEntity('Bar', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'bar.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Bar {
  String get id;
  final String a = 'a', b = 'b';
}
''');
        final r2 = await creator().removeField('Bar', 'b');
        expect(r2.isSuccess, isTrue, reason: r2.error);
        final updated2 = File(path2).readAsStringSync();
        expect(updated2, contains("final String a = 'a';"));
        expect(updated2, isNot(contains("final String b")));
        expect(parseString(content: updated2).errors, isEmpty);
      },
    );

    // #12 — no spurious enum barrel for a retained external Uri; no loss of a real barrel.
    test(
      'remove-field adds no enum barrel for a retained external Uri',
      () async {
        final path = writeEntity('Foo', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  Uri get uri;
}
''');
        final r = await creator().removeField('Foo', 'id');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, isNot(contains('../enums/index.dart')));
        expect(parseString(content: updated).errors, isEmpty);
      },
    );

    test(
      'remove-field keeps the enums barrel a real enum still needs',
      () async {
        final path = writeEntity('Foo', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import '../enums/index.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  Status get status;
  Uri get uri;
}
''');
        final r = await creator().removeField('Foo', 'id');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, contains('../enums/index.dart'));
        expect(updated, contains('Status get status;'));
        expect(parseString(content: updated).errors, isEmpty);
      },
    );

    // #13 — umbrella kept with @ZorphyEntity; sibling kept when another class uses it.
    test(
      'remove-field keeps the zuraffa_core umbrella when @ZorphyEntity remains',
      () async {
        final path = writeEntity('Foo', '''
import 'package:zuraffa_core/zuraffa_core.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  String get name;
}
''');
        final r = await creator().removeField('Foo', 'name');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, contains('package:zuraffa_core/zuraffa_core.dart'));
        expect(updated, contains('String get id;'));
        expect(parseString(content: updated).errors, isEmpty);
      },
    );

    test(
      'remove-field keeps a sibling import another class still uses',
      () async {
        final path = writeMultiClassAt('Foo', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import '../bar/bar.dart';
part 'both.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  String get fooOnly;
}

@ZorphyValue()
class \$Baz {
  \$Bar get ref;
}
''');
        final r = await creator().removeField('Foo', 'fooOnly');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, contains('../bar/bar.dart')); // used by $Baz, kept
        expect(updated, contains(r'$Bar get ref;'));
        expect(parseString(content: updated).errors, isEmpty);
      },
    );

    // #14 — exports/comments between imports preserved.
    test(
      'remove-field preserves exports and comments between imports',
      () async {
        final path = writeEntity('Foo', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
// keep this comment
export 'public_api.dart';
import '../bar/bar.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
  \$Bar get bar;
}
''');
        final r = await creator().removeField('Foo', 'bar');
        expect(r.isSuccess, isTrue, reason: r.error);
        final updated = File(path).readAsStringSync();
        expect(updated, isNot(contains('../bar/bar.dart')));
        expect(updated, contains("export 'public_api.dart'"));
        expect(updated, contains('// keep this comment'));
        expect(parseString(content: updated).errors, isEmpty);
      },
    );

    // #8 — umbrella resolved from the effective output dir, not baseOutputDir.
    test(
      'add-fields resolves the umbrella from the effective output dir',
      () async {
        final pkgA = Directory('${tmp.path}/pkgA')..createSync(recursive: true);
        File('${pkgA.path}/pubspec.yaml').writeAsStringSync('name: pkg_a\n');
        Directory('${pkgA.path}/.dart_tool').createSync(recursive: true);
        File('${pkgA.path}/.dart_tool/package_config.json')
            .writeAsStringSync('{"packages": []}');
        final pkgB = Directory('${tmp.path}/pkgB')..createSync(recursive: true);
        File('${pkgB.path}/pubspec.yaml').writeAsStringSync(
          'name: pkg_b\nzorphy:\n  umbrella:\n    package: my_core\n',
        );
        writeUmbrellaPackage(pkgB.path, 'my_core', ['MyThing']);
        final entityDir = Directory('${pkgB.path}/lib/src/domain/entities/foo')
          ..createSync(recursive: true);
        File('${entityDir.path}/foo.dart').writeAsStringSync('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Foo {
  String get id;
}
''');
        final creator = EntityCreator(
          baseOutputDir: '${pkgA.path}/lib/src/domain/entities',
        );
        final result = await creator.addFields('Foo', [
          const FieldDefinition(name: 'thing', type: r'$MyThing'),
        ], outputDir: '${pkgB.path}/lib/src/domain/entities');
        expect(result.isSuccess, isTrue, reason: result.error);
        final updated = File('${entityDir.path}/foo.dart').readAsStringSync();
        expect(
          updated,
          contains("import 'package:my_core/my_core.dart';"),
          reason:
              'the umbrella comes from the effective output package (pkgB), '
              'not baseOutputDir (pkgA)',
        );
        expect(updated, isNot(contains("import '../my_thing/my_thing.dart'")));
      },
    );

    // #5 — add-variant normalizes variant fields and adds their imports while
    // preserving the union's existing imports.
    test(
      'add-variant normalizes the variant and adds its imports (#5)',
      () async {
        writeEntity('Bar', entitySrc('Bar', 'String get id;'));
        writeEntity('Result', '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class \$Result {
  factory \$Result.success({required String requestId}) = \$Success;

  String get requestId;
}

@ZorphyValue()
class \$Success implements \$Result {
  const \$Success({required this.requestId});
  final String requestId;
}
''');
        final result = await creator().addVariant(
          'Result',
          UnionVariantDefinition(
            name: 'FromBar',
            fields: [FieldDefinition(name: 'bar', type: r'$Bar')],
          ),
        );
        expect(result.isSuccess, isTrue, reason: result.error);
        final updated = File(
          '${tmp.path}/lib/src/domain/entities/result/result.dart',
        ).readAsStringSync();
        expect(updated, contains('../bar/bar.dart')); // #5: import added
        expect(updated, contains(r'final $Bar bar;'));
        expect(
          updated,
          contains('package:zorphy_annotation/zorphy_annotation.dart'),
          reason: 'the union\'s existing import is preserved',
        );
        expect(parseString(content: updated).errors, isEmpty);
      },
    );
  });

  group('EntityCreator', () {
    late Directory basicsTmp;

    setUp(() {
      basicsTmp = Directory.systemTemp.createTempSync('entity_creator_test_');
      File(p.join(basicsTmp.path, 'pubspec.yaml'))
          .writeAsStringSync('name: app\n');
    });

    tearDown(() {
      if (basicsTmp.existsSync()) basicsTmp.deleteSync(recursive: true);
    });

    test('defaults its output dir to lib/src/domain/entities', () {
      expect(EntityCreator().baseOutputDir, 'lib/src/domain/entities');
    });

    test('keeps a custom baseOutputDir verbatim', () {
      expect(
        EntityCreator(baseOutputDir: basicsTmp.path).baseOutputDir,
        basicsTmp.path,
      );
    });

    test(
      'coreVersion is null when the package has no lock naming zuraffa_core',
      () {
        final creator = EntityCreator(baseOutputDir: basicsTmp.path);
        expect(creator.coreVersion, isNull);
      },
    );

    test(
      'packageRelativeOutputDir strips the package root from an absolute path',
      () {
        final out = Directory(p.join(basicsTmp.path, 'lib', 'src', 'entities'))
          ..createSync(recursive: true);
        expect(
          EntityCreator.packageRelativeOutputDir(out.path),
          'lib/src/entities',
        );
      },
    );

    test('packageRelativeOutputDir returns a relative path unchanged', () {
      expect(
        EntityCreator.packageRelativeOutputDir('lib/src/domain/entities'),
        'lib/src/domain/entities',
      );
    });
  });

  group('annotation import surface with process spawns (issue #1418, #1603)', () {
    /// The zorphy package root, located by upward search.
    Directory packageRoot() {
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
      final pkgConfig = '${packageRoot().path}/.dart_tool/package_config.json';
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
  });

  group('not-found / wrong-class paths (EntityCreator failure returns)', () {
    test('removeField on a missing entity returns not-found (140)', () async {
      final result = await creator().removeField('Missing', 'x');
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Entity not found'));
    });

    test('removeField when the class is absent from the file returns '
        'Could not find class definition (147)', () async {
      // The file exists but holds $Bar, not $Foo -> class lookup fails.
      writeEntity('Foo', entitySrc('Bar', 'String get id;'));
      final result = await creator().removeField('Foo', 'id');
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Could not find class definition'));
    });

    test('addIndex on a missing entity returns not-found (346)', () async {
      final result = await creator().addIndex(
        'Missing',
        IndexDefinition.parse('x'),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Entity not found'));
    });

    test('addIndex when the class is absent returns Could not find class '
        'definition (353)', () async {
      writeEntity('Foo', entitySrc('Bar', 'String get id;'));
      final result = await creator().addIndex(
        'Foo',
        IndexDefinition.parse('id'),
      );
      expect(result.isSuccess, isFalse);
      expect(result.error, contains('Could not find class definition'));
    });
  });
}
