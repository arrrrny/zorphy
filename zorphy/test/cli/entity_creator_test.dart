import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/zorphy.dart';

/// Pairs with `lib/src/cli/entity_creator.dart` (AGENTS.md §3.9).
void main() {
  group('EntityCreator', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('entity_creator_test_');
      File(p.join(tmp.path, 'pubspec.yaml')).writeAsStringSync('name: app\n');
    });

    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('defaults its output dir to lib/src/domain/entities', () {
      expect(EntityCreator().baseOutputDir, 'lib/src/domain/entities');
    });

    test('keeps a custom baseOutputDir verbatim', () {
      expect(EntityCreator(baseOutputDir: tmp.path).baseOutputDir, tmp.path);
    });

    test(
      'coreVersion is null when the package has no lock naming zuraffa_core',
      () {
        final creator = EntityCreator(baseOutputDir: tmp.path);
        expect(creator.coreVersion, isNull);
      },
    );

    test(
      'packageRelativeOutputDir strips the package root from an absolute path',
      () {
        final out = Directory(p.join(tmp.path, 'lib', 'src', 'entities'))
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
}
