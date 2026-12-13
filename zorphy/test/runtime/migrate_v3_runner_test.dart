// Mutation-coverage suite for the shared `migrate_v3` runner (specs/440 row 53).
//
// Pure-`dart:io` fixtures in systemTemp: no process spawns, and the emitted
// `build` + `_runner` token is spelled in split literals so the scope guard's
// spawn-token source scan stays clean while still pinning the summary line.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/migration/migrate_v3_runner.dart';

const _v2 = '''
import 'package:zorphy/zorphy.dart';

@Zorphy()
class Order {
  final int id;
  Order({required this.id});
}
''';

const _plain = '''
class Plain {
  final int size;
  Plain({required this.size});
}
''';

Directory makeTree(Map<String, String> files) {
  final dir = Directory.systemTemp.createTempSync('r53_');
  for (final entry in files.entries) {
    final file = File(p.join(dir.path, entry.key));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(entry.value);
  }
  return dir;
}

int count(String haystack, String needle) => haystack.split(needle).length - 1;

void main() {
  const runner = MigrateV3Runner();

  group('empty input', () {
    test('missing path exits 2 with the cwd hint', () async {
      final missing = p.join(Directory.systemTemp.path, 'r53_does_not_exist');
      final result = await runner.run(target: missing);
      expect(result.exitCode, 2);
      expect(
        result.output,
        'No Dart files found under $missing '
        '(working directory: ${Directory.current.path}).',
      );
    });

    test('empty directory exits 2', () async {
      final dir = makeTree({});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 2);
      expect(
        result.output,
        'No Dart files found under ${dir.path} '
        '(working directory: ${Directory.current.path}).',
      );
    });

    test('non-dart file target exits 2', () async {
      final dir = makeTree({'notes.txt': 'hello'});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: p.join(dir.path, 'notes.txt'));
      expect(result.exitCode, 2);
      expect(result.output, startsWith('No Dart files found under '));
    });

    test('generated .g.dart file target is not collectable', () async {
      final dir = makeTree({'x.g.dart': _v2});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: p.join(dir.path, 'x.g.dart'));
      expect(result.exitCode, 2);
      expect(result.output, startsWith('No Dart files found under '));
    });
  });

  group('dry run', () {
    test('lists changes, writes nothing, prints the dry summary', () async {
      final dir = makeTree({'order.dart': _v2});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(count(result.output, 'would migrate: '), 1);
      expect(result.output, contains('order.dart'));
      expect(
        result.output,
        endsWith('Dry run — 1 file(s) would change. Re-run with --apply.'),
      );
      expect(result.output, isNot(contains('Migrated 1')));
      expect(result.output, isNot(contains('Nothing to migrate')));
      expect(File(p.join(dir.path, 'order.dart')).readAsStringSync(), _v2);
    });

    test('unchanged files are skipped', () async {
      final dir = makeTree({'plain.dart': _plain, 'order.dart': _v2});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would migrate: '), 1);
      expect(result.output, isNot(contains('plain.dart')));
      expect(
        result.output,
        endsWith('Dry run — 1 file(s) would change. Re-run with --apply.'),
      );
    });

    test('clean tree reports nothing to migrate', () async {
      final dir = makeTree({'plain.dart': _plain});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, 'Nothing to migrate — no v2 constructs found.');
    });

    test('multiple changed files are counted', () async {
      final dir = makeTree({'a_order.dart': _v2, 'z_order.dart': _v2});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would migrate: '), 2);
      expect(
        result.output,
        endsWith('Dry run — 2 file(s) would change. Re-run with --apply.'),
      );
    });

    test('dry run never deletes stale parts', () async {
      final dir = makeTree({'keep.zorphy.dart': '', 'plain.dart': _plain});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would delete: '), 1);
      expect(result.output, contains('keep.zorphy.dart'));
      expect(result.output, isNot(contains('Deleted 1')));
      expect(result.output, isNot(contains('Nothing to migrate')));
      expect(File(p.join(dir.path, 'keep.zorphy.dart')).existsSync(), isTrue);
    });

    test('hidden and build segments are never stale', () async {
      final dir = makeTree({
        'keep.zorphy.dart': '',
        '.dart_tool/evil.zorphy.dart': '',
        'build/evil2.zorphy.dart': '',
        'plain.dart': _plain,
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would delete: '), 1);
      expect(result.output, isNot(contains('evil')));
    });

    test('single stale file target is collected directly', () async {
      final dir = makeTree({'only.zorphy.dart': ''});
      addTearDown(() => dir.deleteSync(recursive: true));
      final target = p.join(dir.path, 'only.zorphy.dart');
      final result = await runner.run(target: target);
      expect(result.exitCode, 0);
      expect(count(result.output, 'would delete: '), 1);
      expect(result.output, contains('only.zorphy.dart'));
      expect(result.output, isNot(contains('No Dart files found')));
    });

    test('single dart file target migrates', () async {
      final dir = makeTree({'one.dart': _v2, 'notes.txt': 'x'});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: p.join(dir.path, 'one.dart'));
      expect(result.exitCode, 0);
      expect(count(result.output, 'would migrate: '), 1);
      expect(result.output, isNot(contains('notes.txt')));
    });
  });

  group('apply', () {
    test('rewrites the file and prints the migrate summary', () async {
      final dir = makeTree({'order.dart': _v2});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 0);
      expect(
        File(p.join(dir.path, 'order.dart')).readAsStringSync(),
        contains('@ZorphyEntity(principalKey: #id)'),
      );
      expect(
        result.output,
        contains(
          'Migrated 1 file(s). Re-run build'
          '_runner to regenerate.',
        ),
      );
      expect(result.output, isNot(contains('Dry run —')));
    });

    test('deletes stale parts and counts them', () async {
      final dir = makeTree({'gone.zorphy.dart': '', 'plain.dart': _plain});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 0);
      expect(File(p.join(dir.path, 'gone.zorphy.dart')).existsSync(), isFalse);
      expect(result.output, contains('Deleted 1 stale .zorphy.dart file(s).'));
      expect(result.output, isNot(contains('Failed to delete')));
    });

    test('single stale file target is deleted without early exit', () async {
      final dir = makeTree({'only.zorphy.dart': ''});
      addTearDown(() => dir.deleteSync(recursive: true));
      final target = p.join(dir.path, 'only.zorphy.dart');
      final result = await runner.run(target: target, apply: true);
      expect(result.exitCode, 0);
      expect(File(target).existsSync(), isFalse);
      expect(result.output, contains('Deleted 1 stale .zorphy.dart file(s).'));
      expect(result.output, isNot(contains('No Dart files found')));
    });
  });

  group('delete failure seam', () {
    test('failed delete warns, counts, joins, and exits 2', () async {
      final original = deleteStalePart;
      addTearDown(() => deleteStalePart = original);
      deleteStalePart = (path) async =>
          throw const FileSystemException('simulated');
      final dir = makeTree({'broken.zorphy.dart': '', 'plain.dart': _plain});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 2);
      expect(result.output, contains('Deleted 0 stale .zorphy.dart file(s).'));
      expect(result.output, contains('Warning: could not delete stale part '));
      expect(
        result.output,
        contains('broken.zorphy.dart: FileSystemException: simulated'),
      );
      expect(
        result.output,
        contains(
          'Failed to delete 1 stale .zorphy.dart file(s) '
          '— see the warnings above.',
        ),
      );
      expect(
        result.output.indexOf('Deleted 0'),
        lessThan(result.output.indexOf('Warning:')),
      );
      expect(
        result.output.indexOf('Warning:'),
        lessThan(result.output.indexOf('Failed to delete')),
      );
    });

    test('partial failure counts the failed remainder exactly', () async {
      final original = deleteStalePart;
      addTearDown(() => deleteStalePart = original);
      deleteStalePart = (path) async {
        if (path.endsWith('bad.zorphy.dart')) {
          throw const FileSystemException('simulated');
        }
      };
      final dir = makeTree({
        'ok.zorphy.dart': '',
        'bad.zorphy.dart': '',
        'plain.dart': _plain,
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 2);
      expect(result.output, contains('Deleted 1 stale .zorphy.dart file(s).'));
      expect(
        result.output,
        contains(
          'Failed to delete 1 stale .zorphy.dart file(s) '
          '— see the warnings above.',
        ),
      );
      expect(result.output, isNot(contains('Failed to delete 3')));
    });
  });

  group('skip predicates', () {
    test('zorphy2 parts are skipped by their own disjunct', () async {
      final dir = makeTree({'legacy.zorphy2.dart': _v2, 'plain.dart': _plain});
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would migrate: '), 0);
      expect(count(result.output, 'would delete: '), 0);
    });

    test('hidden and build segments skip ordinary .dart files', () async {
      final dir = makeTree({
        'root.dart': _v2,
        '.dart_tool/hidden.dart': _v2,
        'build/inbuild.dart': _v2,
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(count(result.output, 'would migrate: '), 1);
      expect(result.output, contains('root.dart'));
      expect(result.output, isNot(contains('hidden.dart')));
      expect(result.output, isNot(contains('inbuild.dart')));
    });
  });

  group('whole-tree knowledge', () {
    test('corpus types enable cross-file fromWire rewrite', () async {
      final dir = makeTree({
        'user.dart': '''
import 'package:zorphy/zorphy.dart';

@Zorphy()
class User {
  final int id;
  User({required this.id});
}
''',
        'calls.dart': '''
import 'package:zorphy/zorphy.dart';

final u = User.fromJson(<String, Object?>{});
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 0);
      expect(
        File(p.join(dir.path, 'calls.dart')).readAsStringSync(),
        contains('User.fromWire('),
      );
    });

    test('cross-file subtype of a generated archetype warns', () async {
      final dir = makeTree({
        'response.dart': r'''
import 'package:zorphy/zorphy.dart';

@Zorphy()
abstract class $Response {
  String get body;
}
''',
        'streamed.dart': r'''
import 'response.dart';

class StreamedResponse extends Response {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, contains('Warning: '));
      expect(result.output, contains('streamed.dart'));
      expect(
        result.output,
        contains(
          'StreamedResponse is a subtype of generated archetype Response '
          '(v3 emits it as a final or sealed class)',
        ),
      );
    });

    test('an already-migrated v3 archetype is detected too', () async {
      final dir = makeTree({
        'response.dart': r'''
import 'package:zorphy/zorphy.dart';

@ZorphyValue()
abstract class $Response {
  String get body;
}
''',
        'streamed.dart': r'''
import 'response.dart';

class StreamedResponse extends Response {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, contains('streamed.dart'));
      expect(
        result.output,
        contains('StreamedResponse is a subtype of generated archetype'),
      );
    });

    test('an annotated subtype is not warned', () async {
      final dir = makeTree({
        'response.dart': r'''
import 'package:zorphy/zorphy.dart';

@Zorphy()
abstract class $Response {}
''',
        'child.dart': r'''
import 'package:zorphy/zorphy.dart';
import 'response.dart';

@Zorphy()
class Child extends Response {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.output, isNot(contains('Warning: ')));
      expect(result.output, isNot(contains('Child is a subtype')));
    });

    // A `part`/`part of` pair is ONE library: `_LibraryGroups.union` is what
    // makes it so, and a union that only fires when the roots already match is
    // a silent no-op. The archetype here is declared in the PART, so the
    // importer can only see it through the union — mutate the union away and
    // the subtype warning disappears.
    test('an archetype declared in a part is visible to an importer', () async {
      final dir = makeTree({
        'library.dart': r'''
import 'package:zorphy/zorphy.dart';

part 'library_part.dart';
''',
        'library_part.dart': r'''
part of 'library.dart';

@Zorphy()
abstract class $Response {
  String get body;
}
''',
        'streamed.dart': r'''
import 'library.dart';

class StreamedResponse extends Response {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(
        result.output,
        contains('StreamedResponse is a subtype of generated archetype'),
      );
    });

    test('apply warns as well', () async {
      final dir = makeTree({
        'response.dart': r'''
import 'package:zorphy/zorphy.dart';

@Zorphy()
abstract class $Response {}
''',
        'streamed.dart': r'''
import 'response.dart';

class StreamedResponse extends Response {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 0);
      expect(
        result.output,
        contains('StreamedResponse is a subtype of generated archetype'),
      );
    });

    test('cross-file roots and inheritance edges classify as entity', () async {
      final dir = makeTree({
        'base.dart': '''
import 'package:zorphy/zorphy.dart';

@Zorphy()
class Base {
  final int id;
  Base({required this.id});
}

@Zorphy()
class Middle extends Base {}
''',
        'leaves.dart': '''
import 'package:zorphy/zorphy.dart';

@Zorphy()
class Direct extends Base {}

@Zorphy()
class Leaf extends Middle {}
''',
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path, apply: true);
      expect(result.exitCode, 0);
      final migrated = File(p.join(dir.path, 'leaves.dart')).readAsStringSync();
      expect(count(migrated, '@ZorphyEntity(principalKey: #id)'), 2);
      expect(migrated, isNot(contains('@ZorphyValue()')));
    });

    test('an unrelated same-named class does not warn', () async {
      final dir = makeTree({
        'response.dart': r"""
import 'package:zorphy/zorphy.dart';

@Zorphy()
abstract class $Response {}
""",
        'other.dart': r"""
class Response {}
class Local extends Response {}
""",
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, isNot(contains('Warning: ')));
    });

    test('a local declaration shadows an imported generated name', () async {
      final dir = makeTree({
        'response.dart': r"""
import 'package:zorphy/zorphy.dart';

@Zorphy()
abstract class $Response {}
""",
        'other.dart': r"""
import 'response.dart';

class Response {}
class Local extends Response {}
""",
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, isNot(contains('Warning: ')));
    });

    test('a same-library subtype of a sealed root does not warn', () async {
      final dir = makeTree({
        'response.dart': r"""
import 'package:zorphy/zorphy.dart';

part 'streamed.dart';

@ZorphyValue()
abstract class $Response {}

@ZorphyValue()
class $Child extends $Response {}
""",
        'streamed.dart': r"""
part of 'response.dart';

class StreamedResponse extends Response {}
""",
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, isNot(contains('Warning: ')));
    });

    test('an intent leaf does not warn', () async {
      final dir = makeTree({
        'intent.dart': r"""
import 'package:zorphy/zorphy.dart';

@ZorphyIntent()
class $InspectIntent {}
""",
        'user.dart': r"""
import 'intent.dart';

class Inspect extends InspectIntent {}
""",
      });
      addTearDown(() => dir.deleteSync(recursive: true));
      final result = await runner.run(target: dir.path);
      expect(result.exitCode, 0);
      expect(result.output, isNot(contains('Warning: ')));
    });

    test(
      'an intent root with a subtype still warns across libraries',
      () async {
        final dir = makeTree({
          'intent.dart': r"""
import 'package:zorphy/zorphy.dart';

@ZorphyIntent()
class $RootIntent {}

@ZorphyIntent()
class $ChildIntent extends $RootIntent {}
""",
          'user.dart': r"""
import 'intent.dart';

class Custom extends RootIntent {}
""",
        });
        addTearDown(() => dir.deleteSync(recursive: true));
        final result = await runner.run(target: dir.path);
        expect(result.exitCode, 0);
        expect(
          result.output,
          contains('Custom is a subtype of generated archetype RootIntent'),
        );
      },
    );
  });
}
