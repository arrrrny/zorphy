import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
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
      expect(updated, contains('required requestId: String'));
      expect(updated, contains('required message: String'));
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
      expect(updated, contains("@ZorphyIndex(['current.observedAtMillis'])"));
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
}
