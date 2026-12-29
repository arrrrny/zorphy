import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/cli/commands/entity_commands.dart';

/// Pair for `zorphy/lib/src/cli/commands/entity_commands/mutating_commands.dart`
/// (test pairing rule 9): the mutation command classes wired in the CLI.
Future<int?> _run(Command<int> command, List<String> args) =>
    (CommandRunner<int>('zorphy_cli', '')..addCommand(command)).run(args);

String _writeEntity(String root, String name, String source) {
  final snake = name[0].toLowerCase() + name.substring(1);
  final dir = Directory('$root/$snake')..createSync(recursive: true);
  final file = File('${dir.path}/$snake.dart');
  file.writeAsStringSync(source);
  return file.path;
}

void main() {
  late Directory tmp;
  late String output;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('zorphy_mutating_cmd_');
    output = '${tmp.path}/lib/src/domain/entities';
    Directory(output).createSync(recursive: true);
  });

  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  test('remove-field removes the named getter and exits 0', () async {
    final path = _writeEntity(output, 'Foo', r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Foo {
  String get id;
  String get name;
}
''');
    final err = StringBuffer();
    final code = await _run(RemoveFieldCommand(errorOutput: err), [
      'remove-field',
      '--name',
      'Foo',
      '--output',
      output,
      '--field',
      'name',
    ]);
    expect(code, 0, reason: err.toString());
    final updated = File(path).readAsStringSync();
    expect(updated, isNot(contains('get name;')));
    expect(updated, contains('get id;'));
  });

  test('add-variant appends the variant class and factory', () async {
    final path = _writeEntity(output, 'Result', r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'result.zorphy.dart';

@ZorphyUnion()
abstract class $Result {
  factory $Result.success({required String requestId}) = $Success;

  String get requestId;
}

@ZorphyValue()
class $Success implements $Result {
  const $Success({required this.requestId});
  final String requestId;
}
''');
    final err = StringBuffer();
    final code = await _run(AddVariantCommand(errorOutput: err), [
      'add-variant',
      '--name',
      'Result',
      '--output',
      output,
      '--variant',
      'None:',
    ]);
    expect(code, 0, reason: err.toString());
    final updated = File(path).readAsStringSync();
    expect(
      updated,
      matches(
        RegExp(r'factory \$Result\.none\([^)]*\)\s*=\s*\$None;', dotAll: true),
      ),
    );
    expect(updated, contains(r'class $None implements $Result'));
  });

  test(
    'add-index adds @ZorphyIndex and rejects an identical duplicate',
    () async {
      _writeEntity(output, 'Foo', r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'foo.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Foo {
  String get id;
  String get name;
}
''');
      final err = StringBuffer();
      final code = await _run(AddIndexCommand(errorOutput: err), [
        'add-index',
        '--name',
        'Foo',
        '--output',
        output,
        '--index',
        'name',
      ]);
      expect(code, 0, reason: err.toString());
      final path = '$output/foo/foo.dart';
      expect(File(path).readAsStringSync(), contains('@ZorphyIndex(#name)'));

      final duplicateErr = StringBuffer();
      final duplicate = await _run(AddIndexCommand(errorOutput: duplicateErr), [
        'add-index',
        '--name',
        'Foo',
        '--output',
        output,
        '--index',
        'name',
      ]);
      expect(duplicate, 1);
      expect(duplicateErr.toString(), contains('already exists'));
    },
  );
}
