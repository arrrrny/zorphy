/// Row 66 (specs/440): pin DoctorService workflow semantics.
///
/// Seams cover the injected branches; the seam-less default file-system paths
/// run against real temp files. No test spawns a process.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/doctor_service.dart';

ProcessResult _ok(String out, String err, int code) =>
    ProcessResult(0, code, out, err);

void main() {
  test(
    'dry run reports found files as deleted, never deletes or builds',
    () async {
      final service = DoctorService(
        projectDir: '/proj',
        findFiles: (dir, {sourceDirs = const ['lib']}) => [
          '$dir/a.zorphy.dart',
        ],
        deleteFile: (_) => fail('dry run must not delete'),
        processRunner: (exe, args, {workingDirectory}) async =>
            fail('dry run must not run a process'),
        readFile: (_) => fail('dry run must not read'),
      );
      final result = await service.run(dryRun: true);
      expect(result.deletedFiles, ['/proj/a.zorphy.dart']);
      expect(result.regeneratedCount, 0);
      expect(result.remainingInvalidTypeFiles, isEmpty);
      expect(result.buildOutput, isEmpty);
      expect(result.buildExitCode, isNull);
      expect(result.dryRun, isTrue);
      expect(result.projectDir, '/proj');
    },
  );

  test('custom sourceDirs are forwarded to the finder', () async {
    List<String>? seenDirs;
    String? seenDir;
    final service = DoctorService(
      projectDir: '/proj',
      sourceDirs: const ['lib', 'pkg/foo'],
      findFiles: (dir, {sourceDirs = const ['lib']}) {
        seenDir = dir;
        seenDirs = sourceDirs;
        return const <String>[];
      },
    );
    await service.run(dryRun: true);
    expect(seenDir, '/proj');
    expect(seenDirs, ['lib', 'pkg/foo']);
  });

  test('constructor defaults: sourceDirs is just lib, seams start unset', () {
    final service = DoctorService(projectDir: '/proj');
    expect(service.sourceDirs, ['lib']);
    expect(service.projectDir, '/proj');
    expect(service.findFiles, isNull);
    expect(service.deleteFile, isNull);
    expect(service.processRunner, isNull);
    expect(service.readFile, isNull);
  });

  test(
    'apply: partial deletes, build args, join, regen count, InvalidType scan, unreadable skip',
    () async {
      var phase = 0;
      final service = DoctorService(
        projectDir: '/proj',
        findFiles: (dir, {sourceDirs = const ['lib']}) {
          phase++;
          return phase == 1
              ? const ['/proj/old1.zorphy.dart', '/proj/old2.zorphy.dart']
              : const ['/proj/new1.zorphy.dart', '/proj/new2.zorphy.dart'];
        },
        deleteFile: (path) => path.endsWith('old1.zorphy.dart'),
        processRunner: (exe, args, {workingDirectory}) async {
          expect(exe, 'dart');
          expect(args, [
            'run',
            'build'
                '_runner',
            'build',
            '--delete-conflicting-outputs',
          ]);
          expect(workingDirectory, '/proj');
          return _ok('OUT', 'ERR', 0);
        },
        readFile: (path) {
          if (path.endsWith('new2.zorphy.dart')) throw const OSError('gone');
          return path.endsWith('new1.zorphy.dart')
              ? 'const broken = InvalidType;'
              : 'const fine = 1;';
        },
      );
      final result = await service.run();
      expect(result.deletedFiles, ['/proj/old1.zorphy.dart']);
      expect(result.regeneratedCount, 2);
      expect(result.remainingInvalidTypeFiles, ['/proj/new1.zorphy.dart']);
      expect(result.buildOutput, 'OUT\nERR');
      expect(result.buildExitCode, 0);
      expect(result.dryRun, isFalse);
    },
  );

  test(
    'apply: failing build surfaces exit code and stderr-only output',
    () async {
      final service = DoctorService(
        projectDir: '/p',
        findFiles: (dir, {sourceDirs = const ['lib']}) => const <String>[],
        processRunner: (exe, args, {workingDirectory}) async =>
            _ok('', 'boom', 5),
      );
      final result = await service.run();
      expect(result.buildExitCode, 5);
      expect(result.buildOutput, '\nboom');
      expect(result.regeneratedCount, 0);
      expect(result.deletedFiles, isEmpty);
    },
  );

  group('default file-system paths (no finder/delete/read seams)', () {
    late Directory tmp;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('r66_doctor');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test(
      'finder walks each existing sourceDir and keeps only .zorphy.dart files',
      () async {
        File(p.join(tmp.path, 'lib', 'a.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        File(p.join(tmp.path, 'lib', 'b.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        File(p.join(tmp.path, 'pkg', 'c.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        // 'missing' never exists: the existsSync guard must skip it silently.
        final service = DoctorService(
          projectDir: tmp.path,
          sourceDirs: const ['lib', 'pkg', 'missing'],
        );
        final result = await service.run(dryRun: true);
        expect(result.deletedFiles.toSet(), {
          p.join(tmp.path, 'lib', 'a.zorphy.dart'),
          p.join(tmp.path, 'pkg', 'c.zorphy.dart'),
        });
      },
    );

    test(
      'finder joins projectDir BEFORE the sourceDir (root strays stay unseen)',
      () async {
        File(p.join(tmp.path, 'lib', 'a.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        File(p.join(tmp.path, 'stray.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        final service = DoctorService(projectDir: tmp.path);
        final result = await service.run(dryRun: true);
        expect(result.deletedFiles, [p.join(tmp.path, 'lib', 'a.zorphy.dart')]);
      },
    );

    test(
      'default delete removes real files, reports missing ones as kept',
      () async {
        final doomed = File(p.join(tmp.path, 'lib', 'x.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');
        var phase = 0;
        final rebuiltPath = p.join(tmp.path, 'lib', 'rebuilt.zorphy.dart');
        final service = DoctorService(
          projectDir: tmp.path,
          findFiles: (dir, {sourceDirs = const ['lib']}) {
            phase++;
            return phase == 1
                ? [doomed.path, p.join(tmp.path, 'lib', 'ghost.zorphy.dart')]
                : [rebuiltPath];
          },
          processRunner: (exe, args, {workingDirectory}) async {
            File(rebuiltPath)
              ..createSync(recursive: true)
              ..writeAsStringSync('clean');
            return _ok('done', '', 0);
          },
        );
        final result = await service.run();
        expect(doomed.existsSync(), isFalse);
        expect(result.deletedFiles, [doomed.path]);
        expect(result.regeneratedCount, 1);
        expect(result.remainingInvalidTypeFiles, isEmpty);
      },
    );

    test(
      'default reader feeds the scan; reader errors on a directory are swallowed',
      () async {
        final bad = File(p.join(tmp.path, 'lib', 'bad.zorphy.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('final InvalidType t = 0;');
        final dirPart = Directory(p.join(tmp.path, 'lib', 'dir.zorphy.dart'))
          ..createSync(recursive: true);
        final service = DoctorService(
          projectDir: tmp.path,
          findFiles: (dir, {sourceDirs = const ['lib']}) => [
            bad.path,
            dirPart.path,
          ],
          deleteFile: (path) => true,
          processRunner: (exe, args, {workingDirectory}) async =>
              _ok('', '', 0),
        );
        final result = await service.run();
        expect(result.remainingInvalidTypeFiles, [bad.path]);
        expect(result.regeneratedCount, 2);
      },
    );
  });
}
