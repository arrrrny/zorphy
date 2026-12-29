import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// End-to-end repro of issue #1418 through the real CLI path
/// (`EntityCreator.create` → `EntityTemplateGenerator.generate`): the scaffold
/// must pick the annotation surface from the consumer's LOCKED zuraffa_core
/// version — the umbrella barrel from dev.68 (which re-exports the zorro
/// surface), the direct annotation package below it.
void _writePackage(String root, String coreVersion) {
  File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: test_pkg\n');
  File(p.join(root, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "$coreVersion"
''');
  Directory(p.join(root, 'lib/src/domain/entities'))
      .createSync(recursive: true);
}

Future<String> _generate(String root, String coreVersion) async {
  _writePackage(root, coreVersion);
  final creator = EntityCreator(
    baseOutputDir: p.join(root, 'lib/src/domain/entities'),
  );
  final r = await creator.create(
    EntityConfig(
      name: 'CartLine',
      archetype: ZorphyArchetype.entity,
      fields: [FieldDefinition(name: 'id', type: 'String')],
    ),
  );
  expect(r.isSuccess, isTrue, reason: r.error);
  return File(p.join(root, 'lib/src/domain/entities/cart_line/cart_line.dart'))
      .readAsStringSync();
}

void main() {
  test(
    'a dev.68+ consumer scaffold imports zuraffa_core, not zorro_annotation',
    () async {
      final root = Directory.systemTemp.createTempSync('zc1418_');
      addTearDown(() => root.deleteSync(recursive: true));
      final source = await _generate(root.path, '8.0.0-dev.68');

      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
      );
      expect(
        source,
        isNot(
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        ),
      );
      // the umbrella is the annotation source AND emitted once
      expect(
        source.split('package:zuraffa_core/zuraffa_core.dart').length - 1,
        1,
      );
      // and the archetype annotation still resolves through the umbrella
      expect(source, contains('@ZorphyEntity(principalKey: #id)'));
    },
  );

  test(
    'a below-dev.68 consumer scaffold keeps the direct annotation import',
    () async {
      final root = Directory.systemTemp.createTempSync('zc1418b_');
      addTearDown(() => root.deleteSync(recursive: true));
      final source = await _generate(root.path, '8.0.0-dev.67');

      expect(
        source,
        contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
      );
    },
  );

  test('a package with no lock keeps the direct annotation import', () async {
    final root = Directory.systemTemp.createTempSync('zc1418c_');
    addTearDown(() => root.deleteSync(recursive: true));
    final pkg = root.path;
    File(p.join(pkg, 'pubspec.yaml')).writeAsStringSync('name: test_pkg\n');
    Directory(p.join(pkg, 'lib/src/domain/entities'))
        .createSync(recursive: true);
    final creator = EntityCreator(
      baseOutputDir: p.join(pkg, 'lib/src/domain/entities'),
    );
    final r = await creator.create(
      EntityConfig(
        name: 'CartLine',
        archetype: ZorphyArchetype.entity,
        fields: [FieldDefinition(name: 'id', type: 'String')],
      ),
    );
    expect(r.isSuccess, isTrue, reason: r.error);
    final source = File(
      p.join(pkg, 'lib/src/domain/entities/cart_line/cart_line.dart'),
    ).readAsStringSync();
    expect(
      source,
      contains("import 'package:zorphy_annotation/zorphy_annotation.dart';"),
    );
  });
}
