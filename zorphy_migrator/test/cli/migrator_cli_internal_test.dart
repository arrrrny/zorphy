import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/cli.dart';
import 'package:zorphy_migrator/src/model.dart';

/// Pairs with `lib/src/cli/migrator_cli_internal.dart` (AGENTS.md §3.9):
/// the temp-file staging `--apply` uses to replace a source atomically.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('migrator_internal_'));
  tearDown(() => root.deleteSync(recursive: true));

  String write(String relative, String content) {
    final file = File(p.join(root.path, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    return file.path;
  }

  FreezedClassModel model({
    required String filePath,
    required int spanStart,
    required int spanEnd,
  }) => FreezedClassModel(
    name: 'User',
    filePath: filePath,
    typeParameters: const [],
    fields: const [],
    variants: const [],
    hasFromJson: false,
    hasToJson: false,
    isUnfreezed: false,
    manualItems: const [],
    spanStart: spanStart,
    spanEnd: spanEnd,
  );

  MigratorCli cliReturning(List<FreezedClassModel> models) =>
      MigratorCli(detectModels: (_) async => models);

  test('apply stages the replacement in the target directory and leaves no temp file', () async {
    const source = 'class User {}\n';
    final file = write('nested/user.dart', source);
    final cli = cliReturning([
      model(filePath: file, spanStart: 0, spanEnd: source.length),
    ]);
    expect(
      await cli.run(['migrate', root.path, '--apply']),
      MigratorCli.exitClean,
    );
    expect(File(file).readAsStringSync(), isNot(source));
    expect(
      Directory(p.join(root.path, 'nested'))
          .listSync()
          .map((e) => p.basename(e.path))
          .toList(),
      ['user.dart'],
      reason: 'the staged temp file is renamed away, never left beside it',
    );
  });

  test('a dry run never creates a temp file beside the source', () async {
    const source = 'class User {}\n';
    final file = write('user.dart', source);
    final cli = cliReturning([
      model(filePath: file, spanStart: 0, spanEnd: source.length),
    ]);
    expect(await cli.run(['migrate', root.path]), MigratorCli.exitClean);
    expect(File(file).readAsStringSync(), source);
    expect(root.listSync().map((e) => p.basename(e.path)).toList(), [
      'user.dart',
    ]);
  });
}
