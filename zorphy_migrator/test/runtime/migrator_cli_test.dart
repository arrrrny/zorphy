import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy_migrator/src/cli.dart';

/// Row 76 (specs/440): pin `MigratorCli.run` through exit codes and temp-dir
/// side effects only — the CLI writes progress to stdout/stderr, which the
/// test zone cannot intercept.
///
/// Fixtures use the EXCHANGEABLE dialect (`@ExchangeableObject()` etc.):
/// those annotations are matched by simple name and need no import, so the
/// temp files resolve inside the surrounding zorphy_migrator analysis
/// context without a nested package (`freezed_annotation` is a dev-only dep).
void main() {
  final base = Directory(p.join(Directory.current.path, 'test', 'runtime', 'tmp', 'cli76'));

  setUpAll(() {
    if (base.existsSync()) base.deleteSync(recursive: true);
    base.createSync(recursive: true);
  });
  tearDownAll(() {
    if (base.existsSync()) base.deleteSync(recursive: true);
  });

  /// Creates a fresh scenario directory and writes `rel -> content` files.
  String scenario(String name, Map<String, String> files) {
    final dir = Directory(p.join(base.path, name))
      ..createSync(recursive: true);
    for (final e in files.entries) {
      final f = File(p.join(dir.path, e.key))..createSync(recursive: true);
      f.writeAsStringSync(e.value);
    }
    return dir.path;
  }

  Future<int> run(List<String> args) => MigratorCli().run(args);

  const valueObject = '''
@ExchangeableObject()
class Foo_ {
  final int id;
  Foo_({required this.id});
}
''';

  const enumModel = '''
@ExchangeableEnum()
class Color_ {
  static const red = _internal(0);
  static const green = _internal(1);
}
''';

  const customGetter = '''
@ExchangeableObject()
class Bar_ {
  final int id;
  Bar_({required this.id});
  int get doubled => id * 2;
}
''';

  group('usage and parse errors', () {
    test('--help exits clean', () async {
      expect(await run(['--help']), MigratorCli.exitClean);
    });

    test('missing subcommand exits 2', () async {
      expect(await run(const []), MigratorCli.exitAnalysisError);
      expect(await run(['migrate']), MigratorCli.exitAnalysisError);
      expect(await run(['other', 'x']), MigratorCli.exitAnalysisError);
    });

    test('unknown flag exits 2', () async {
      expect(await run(['migrate', '.', '--bogus']), MigratorCli.exitAnalysisError);
    });
  });

  group('file collection', () {
    test('nonexistent target collects nothing → 2', () async {
      expect(
        await run(['migrate', p.join(base.path, 'absent')]),
        MigratorCli.exitAnalysisError,
      );
    });

    test('non-dart file target → 2', () async {
      final d = scenario('notdart', {'readme.md': 'x'});
      expect(
        await run(['migrate', p.join(d, 'readme.md')]),
        MigratorCli.exitAnalysisError,
      );
    });

    test('generated suffixes are skipped → 2', () async {
      final d = scenario('generated', {'a.g.dart': valueObject});
      expect(
        await run(['migrate', d]),
        MigratorCli.exitAnalysisError,
      );
    });

    test('dot-directories are skipped → 2', () async {
      final d = scenario('dotdir', {'.hidden/a.dart': valueObject});
      expect(await run(['migrate', d]), MigratorCli.exitAnalysisError);
    });

    test('part-of files are dropped from the scan', () async {
      final d = scenario('partof', {
        'x.part.dart': "part of 'y.dart';\n\n@ExchangeableEnum()\nclass C_ {}\n",
      });
      expect(await run(['migrate', d]), MigratorCli.exitAnalysisError);
      expect(
        File(p.join(d, 'x.part.dart')).readAsStringSync(),
        contains('@ExchangeableEnum()'),
      );
    });

    test('_br_ shared parts are dropped even without a part-of header', () async {
      final d = scenario('brpart', {'_br_/z.part.dart': valueObject});
      expect(await run(['migrate', d]), MigratorCli.exitAnalysisError);
    });

    test('package-root trees apply across lib/test dirs', () async {
      final d = scenario('pkgroot', {
        'pubspec.yaml': 'name: tmp_pkg\n',
        'lib/keep.dart': 'int x = 1;\n',
        'test/a_test.dart': valueObject,
        'integration_test/b_test.dart': enumModel,
        'test/c.g.dart': valueObject, // generated: skipped
      });
      expect(await run(['migrate', d, '--apply']), MigratorCli.exitClean);
      expect(
        File(p.join(d, 'test/a_test.dart')).readAsStringSync(),
        contains('@ZorphyValue()'),
      );
      expect(
        File(p.join(d, 'integration_test/b_test.dart')).readAsStringSync(),
        contains('enum Color'),
      );
      expect(
        File(p.join(d, 'test/c.g.dart')).readAsStringSync(),
        contains('ExchangeableObject'),
      );
      expect(File(p.join(d, 'lib/keep.dart')).readAsStringSync(), 'int x = 1;\n');
    });

    test('a symlinked test dir is scanned only via the package roots', () async {
      final d = p.join(base.path, 'symlinkroot');
      final realTests = Directory(p.join(base.path, 'symlinked_tests'))
        ..createSync(recursive: true);
      File(p.join(realTests.path, 'a_test.dart')).writeAsStringSync(valueObject);
      Directory(d).createSync();
      File(p.join(d, 'pubspec.yaml')).writeAsStringSync('name: tmp_pkg\n');
      Link(p.join(d, 'test')).createSync(realTests.path);
      expect(await run(['migrate', d, '--apply']), MigratorCli.exitClean);
      expect(
        File(p.join(realTests.path, 'a_test.dart')).readAsStringSync(),
        contains('@ZorphyValue()'),
      );
    });
  });

  group('model discovery', () {
    test('dart files without models warn → 1', () async {
      final d = scenario('nomodels', {'a.dart': 'int x = 1;\n'});
      expect(await run(['migrate', d]), MigratorCli.exitManualItems);
    });

    test('exchangeable model migrates cleanly → 0, dry-run keeps source', () async {
      final d = scenario('dryrun', {'f.dart': valueObject});
      expect(await run(['migrate', d]), MigratorCli.exitClean);
      expect(
        File(p.join(d, 'f.dart')).readAsStringSync(),
        valueObject,
      );
    });

    test('--apply rewrites the value object', () async {
      final d = scenario('apply', {'f.dart': valueObject});
      expect(await run(['migrate', d, '--apply']), MigratorCli.exitClean);
      final out = File(p.join(d, 'f.dart')).readAsStringSync();
      expect(out, contains('@ZorphyValue()'));
      expect(out, contains(r'abstract class $Foo'));
      expect(out, isNot(contains('@ExchangeableObject')));
    });

    test('enum conversion is clean and reports as converted', () async {
      final d = scenario('enumclean', {'e.dart': enumModel});
      final rp = p.join(base.path, 'enumclean-report.md');
      expect(await run(['migrate', d, '--apply', '--report', rp]), MigratorCli.exitClean);
      expect(File(p.join(d, 'e.dart')).readAsStringSync(), contains('enum Color'));
      final report = File(rp).readAsStringSync();
      expect(report, contains('Color'));
      expect(report, contains('Exchangeable'));
    });
  });

  group('manual reporting and exit codes', () {
    test('manual items keep exit 0 without the flag', () async {
      final d = scenario('manual-ok', {'m.dart': customGetter});
      expect(await run(['migrate', d]), MigratorCli.exitClean);
      expect(File(p.join(d, 'm.dart')).readAsStringSync(), customGetter);
    });

    test('--fail-on-manual turns them into exit 1', () async {
      final d = scenario('manual-fail', {'m.dart': customGetter});
      expect(
        await run(['migrate', d, '--fail-on-manual']),
        MigratorCli.exitManualItems,
      );
    });

    test('--report writes markdown and the file survives', () async {
      final d = scenario('report', {'m.dart': customGetter});
      final rp = p.join(base.path, 'report-out.md');
      expect(await run(['migrate', d, '--report', rp]), MigratorCli.exitClean);
      final report = File(rp).readAsStringSync();
      expect(report, contains('m.dart'));
      expect(report, contains('doubled'));
      expect(File(p.join(d, 'm.dart')).readAsStringSync(), customGetter);
    });
  });
}
