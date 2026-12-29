import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/migration/migrate_v3_runner.dart';

/// Pairs with `lib/src/migration/migrate_v3_runner.dart` (AGENTS.md §3.9,
/// issue #1118).
///
/// The runner is the tree-level half of the codemod: it collects the files,
/// feeds the cross-file facts, moves a part's `json_annotation` import into
/// its library, and formats subtype diagnostics with their location.
void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('migrate_v3_runner_'));
  tearDown(() => root.deleteSync(recursive: true));

  void write(String relative, String content) {
    File(p.join(root.path, relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
  }

  String read(String relative) =>
      File(p.join(root.path, relative)).readAsStringSync();

  group('part-of import handling', () {
    const library = '''
import 'package:zorphy/zorphy.dart';

part 'user.part.dart';
''';
    const part = '''
part of 'user.dart';

@Zorphy2()
class \$User {}

@JsonKey(name: 'top')
const top = 1;
''';

    test('--apply moves the import into the owning library', () async {
      write('lib/user.dart', library);
      write('lib/user.part.dart', part);

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
        apply: true,
      );

      expect(result.exitCode, 0, reason: result.output);
      expect(
        read('lib/user.dart'),
        contains("import 'package:json_annotation/json_annotation.dart';"),
      );
      expect(
        read('lib/user.part.dart'),
        isNot(contains('TODO(zorphy-migrate)')),
      );
    });

    test('dry run lists both sides without writing', () async {
      write('lib/user.dart', library);
      write('lib/user.part.dart', part);

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
      );

      expect(result.output, contains('would migrate:'));
      expect(result.output, contains('user.dart'));
      expect(result.output, contains('user.part.dart'));
      expect(read('lib/user.dart'), library);
      expect(read('lib/user.part.dart'), part);
    });

    test('a package: part keeps the TODO (documented boundary)', () async {
      write('lib/user.part.dart', '''
part of 'package:other/user.dart';

@Zorphy2()
class \$User {}

@JsonKey(name: 'top')
const top = 1;
''');

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
        apply: true,
      );

      expect(result.exitCode, 0, reason: result.output);
      expect(read('lib/user.part.dart'), contains('TODO(zorphy-migrate)'));
    });
  });

  group('subtype diagnostics', () {
    test('name the file, line, column and both safe remediations', () async {
      write('lib/response.dart', r'''
import 'package:zorphy/zorphy.dart';

@ZorphyValue()
abstract class $Response {
  String get body;
}
''');
      write('lib/streamed.dart', r'''
import 'response.dart';

class StreamedResponse extends Response {}
''');

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
      );

      expect(result.exitCode, 0, reason: result.output);
      expect(result.output, contains('streamed.dart:3:1:'));
      expect(
        result.output,
        contains('StreamedResponse is a subtype of generated archetype'),
      );
      expect(
        result.output,
        contains('annotate StreamedResponse with its own zorphy archetype'),
      );
      expect(result.output, contains('or stop extending Response'));
    });
  });

  group('package: URI resolution (issue #1460)', () {
    test('resolves a same-package package: import via pubspec.yaml', () async {
      // A same-package `package:` import must be resolved against pubspec.yaml
      // so a subtype reached through it is still linked to the generated
      // archetype (previously it was not a file of the tree).
      write('pubspec.yaml', 'name: migtest\n');
      write('lib/model.dart', r'''
import 'package:zorphy/zorphy.dart';

@ZorphyValue()
abstract class $Response {
  String get body;
}
''');
      write('lib/streamed.dart', r'''
import 'package:migtest/lib/model.dart';

class StreamedResponse extends Response {}
''');

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
      );

      expect(result.exitCode, 0, reason: result.output);
      expect(result.output, contains('streamed.dart:3:1:'));
      expect(
        result.output,
        contains('StreamedResponse is a subtype of generated archetype'),
      );
    });

    test('a dependency package: URI is still not a file of the tree', () async {
      write('pubspec.yaml', 'name: migtest\n');
      write('lib/local.dart', r'''
import 'package:zorphy/zorphy.dart';

@ZorphyValue()
abstract class $Local {
  String get x;
}
''');
      write('lib/uses_dep.dart', r'''
import 'package:other/lib/dep.dart';

class UsesDep extends Local {}
''');

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
      );

      // `package:other/...` is a dependency, not in the tree: no resolution,
      // so no cross-file link is invented for it.
      expect(result.exitCode, 0, reason: result.output);
      expect(result.output, isNot(contains('UsesDep is a subtype')));
    });
  });

  group('result shape', () {
    test('no Dart files is a usage error naming the target', () async {
      final result = await const MigrateV3Runner().run(target: root.path);
      expect(result.exitCode, 2);
      expect(result.output, contains('No Dart files found under'));
    });

    test('nothing to migrate is a clean, explicit message', () async {
      write('lib/plain.dart', 'class Plain {}\n');
      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
      );
      expect(result.exitCode, 0);
      expect(result.output, contains('Nothing to migrate'));
    });

    test('a symlinked descendant is never followed out of the tree', () async {
      final outside = Directory.systemTemp.createTempSync(
        'migrate_v3_outside_',
      );
      addTearDown(() => outside.deleteSync(recursive: true));
      final stalePart = File(p.join(outside.path, 'stale.zorphy.dart'))
        ..writeAsStringSync('// stale part outside the tree\n');
      final legacy = File(p.join(outside.path, 'legacy.dart'))
        ..writeAsStringSync('@Zorphy2()\nclass \$Legacy {}\n');
      write('lib/plain.dart', 'class Plain {}\n');
      Link(p.join(root.path, 'lib', 'linked')).createSync(outside.path);

      final result = await const MigrateV3Runner().run(
        target: p.join(root.path, 'lib'),
        apply: true,
      );

      expect(result.exitCode, 0, reason: result.output);
      expect(
        stalePart.existsSync(),
        isTrue,
        reason:
            'a stale part outside the tree must never be deleted through '
            'a link',
      );
      expect(
        legacy.readAsStringSync(),
        '@Zorphy2()\nclass \$Legacy {}\n',
        reason: 'a file outside the tree must never be migrated through a link',
      );
    });
  });
}
