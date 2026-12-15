import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/cli.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Pairs with `lib/src/cli.dart` (AGENTS.md §3.9, issue #1118).
///
/// The CLI owns argument parsing, the exit-code contract and file collection;
/// model detection is injected so each branch is reached without a real
/// analyzer run.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('migrator_cli_'));
  tearDown(() => root.deleteSync(recursive: true));

  String write(String relative, String content) {
    final file = File(p.join(root.path, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  MigratorCli cliReturning(List<FreezedClassModel> models) =>
      MigratorCli(detectModels: (_) async => models);

  FreezedClassModel model({
    String name = 'User',
    String? filePath,
    List<ManualItem> manualItems = const [],
    bool isUnfreezed = false,
    ModelDialect dialect = ModelDialect.freezed,
  }) => FreezedClassModel(
    name: name,
    filePath: filePath ?? p.join(root.path, 'user.dart'),
    typeParameters: const [],
    fields: const [],
    variants: const [],
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: isUnfreezed,
    manualItems: manualItems,
    dialect: dialect,
    spanStart: 0,
    spanEnd: 0,
  );

  group('argument parsing', () {
    test('--help prints usage and exits clean', () async {
      final result = await MigratorCli().run(['--help']);
      expect(result, MigratorCli.exitClean);
    });

    test('no arguments is a usage error', () async {
      expect(await MigratorCli().run([]), MigratorCli.exitAnalysisError);
    });

    test('a missing path after migrate is a usage error', () async {
      expect(
        await MigratorCli().run(['migrate']),
        MigratorCli.exitAnalysisError,
      );
    });

    test('an unknown option is an analysis error, not a crash', () async {
      expect(
        await MigratorCli().run(['migrate', root.path, '--bogus']),
        MigratorCli.exitAnalysisError,
      );
    });
  });

  group('file collection', () {
    test('a target with no Dart files is an analysis error', () async {
      expect(
        await MigratorCli().run(['migrate', root.path]),
        MigratorCli.exitAnalysisError,
      );
    });

    test('generated parts are skipped', () async {
      write('model.freezed.dart', '// generated\n');
      write('model.g.dart', '// generated\n');
      write('model.zorphy.dart', '// generated\n');
      expect(
        await MigratorCli().run(['migrate', root.path]),
        MigratorCli.exitAnalysisError,
        reason: 'only generated files exist, so nothing is migratable',
      );
    });

    test('a shared part file is skipped', () async {
      write('shared.part.dart', 'part of "library.dart";\nclass User {}\n');
      expect(
        await MigratorCli().run(['migrate', root.path]),
        MigratorCli.exitAnalysisError,
      );
    });

    test('a real source reaches detection', () async {
      final file = write('user.dart', 'class User {}\n');
      final seen = <String>[];
      final cli = MigratorCli(
        detectModels: (files) async {
          seen.addAll(files);
          return const [];
        },
      );
      await cli.run(['migrate', root.path]);
      expect(seen, [file]);
    });
  });

  group('detection outcomes', () {
    test('no models found warns and exits with manual items', () async {
      write('user.dart', 'class User {}\n');
      expect(
        await cliReturning(const []).run(['migrate', root.path]),
        MigratorCli.exitManualItems,
      );
    });

    test('a detector failure is reported as an analysis error', () async {
      write('user.dart', 'class User {}\n');
      final cli = MigratorCli(
        detectModels: (_) async => throw StateError('boom'),
      );
      expect(
        await cli.run(['migrate', root.path]),
        MigratorCli.exitAnalysisError,
      );
    });
  });

  group('manual items and the report', () {
    test('manual items do not fail the run by default', () async {
      final file = write('user.dart', 'class User {}\n');
      final cli = cliReturning([
        model(
          filePath: file,
          manualItems: [
            ManualItem(
              filePath: file,
              line: 1,
              construct: 'User.custom',
              reason: 'custom method',
            ),
          ],
        ),
      ]);
      expect(await cli.run(['migrate', root.path]), MigratorCli.exitClean);
    });

    test('--fail-on-manual turns manual items into exit 1', () async {
      final file = write('user.dart', 'class User {}\n');
      final cli = cliReturning([
        model(
          filePath: file,
          manualItems: [
            ManualItem(
              filePath: file,
              line: 1,
              construct: 'User.custom',
              reason: 'custom method',
            ),
          ],
        ),
      ]);
      expect(
        await cli.run(['migrate', root.path, '--fail-on-manual']),
        MigratorCli.exitManualItems,
      );
    });

    test('--report writes the markdown report', () async {
      final file = write('user.dart', 'class User {}\n');
      final report = p.join(root.path, 'report.md');
      final cli = cliReturning([
        model(
          filePath: file,
          manualItems: [
            ManualItem(
              filePath: file,
              line: 1,
              construct: 'User.custom',
              reason: 'custom method',
            ),
          ],
        ),
      ]);
      await cli.run(['migrate', root.path, '--report', report]);
      expect(File(report).readAsStringSync(), contains('User.custom'));
    });
  });
}
