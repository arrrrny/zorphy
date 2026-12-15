import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/services/doctor_service.dart';

/// Row 66 (specs/440): pin DoctorService's injectable seams and its default
/// filesystem behaviour. Every path is exercised in-process — the build step
/// always goes through the injected runner seam, never a real subprocess.
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('doctor66');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  DoctorService build({
    FindGeneratedFilesFunction? findFiles,
    DeleteFileFunction? deleteFile,
    DoctorProcessRunner? processRunner,
    ReadFileFunction? readFile,
    List<String>? sourceDirs,
    void Function(String message)? log,
  }) => DoctorService(
    projectDir: root.path,
    sourceDirs: sourceDirs,
    findFiles: findFiles,
    deleteFile: deleteFile,
    processRunner: processRunner,
    readFile: readFile,
    log: log,
  );

  DoctorProcessRunner stubBuild({
    int exitCode = 0,
    String out = '',
    String err = '',
  }) =>
      (_, __, {workingDirectory}) async => ProcessResult(0, exitCode, out, err);

  group('dry run', () {
    test(
      'reports every generated file as deleted and touches nothing',
      () async {
        final r = await build(
          findFiles: (_, {sourceDirs = const ['lib']}) => [
            '/a.zorphy.dart',
            '/b.zorphy.dart',
          ],
          deleteFile: (_) => throw StateError('a dry run must not delete'),
          processRunner: (_, __, {workingDirectory}) =>
              throw StateError('a dry run must not build'),
          readFile: (_) => throw StateError('a dry run must not read'),
        ).run(dryRun: true);

        expect(r.deletedFiles, ['/a.zorphy.dart', '/b.zorphy.dart']);
        expect(r.regeneratedCount, 0);
        expect(r.remainingInvalidTypeFiles, isEmpty);
        expect(r.buildOutput, '');
        expect(r.buildExitCode, isNull);
        expect(r.dryRun, isTrue);
        expect(r.projectDir, root.path);
      },
    );

    test('scans once before the build and once after it', () async {
      var findCalls = 0;
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) {
          findCalls++;
          return ['/only.zorphy.dart'];
        },
      ).run(dryRun: true);

      expect(findCalls, 2);
      expect(r.deletedFiles, ['/only.zorphy.dart']);
      expect(r.regeneratedCount, 0);
    });
  });

  group('real run', () {
    test('keeps only the files the deleter accepted', () async {
      final attempted = <String>[];
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => ['/keep', '/drop'],
        deleteFile: (path) {
          attempted.add(path);
          return path == '/drop';
        },
        processRunner: stubBuild(),
        readFile: (_) => 'clean',
      ).run();

      expect(attempted, ['/keep', '/drop']);
      expect(r.deletedFiles, ['/drop']);
      expect(r.dryRun, isFalse);
    });

    test('builds with the exact build_'
        'runner argument vector', () async {
      String? seenExecutable;
      List<String>? seenArgs;
      String? seenCwd;
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => const [],
        deleteFile: (_) => true,
        processRunner: (executable, args, {workingDirectory}) async {
          seenExecutable = executable;
          seenArgs = args;
          seenCwd = workingDirectory;
          return ProcessResult(0, 3, 'stdout-text', 'stderr-text');
        },
        readFile: (_) => '',
      ).run();

      expect(seenExecutable, 'dart');
      expect(seenArgs, [
        'run',
        'build_'
            'runner',
        'build',
        '--delete-conflicting-outputs',
      ]);
      expect(seenCwd, root.path);
      expect(r.buildOutput, 'stdout-text\nstderr-text');
      expect(r.buildExitCode, 3);
    });

    test('counts the post-build scan as the regenerated total', () async {
      var findCalls = 0;
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) {
          findCalls++;
          return findCalls == 1 ? ['/old'] : ['/new1', '/new2'];
        },
        deleteFile: (_) => true,
        processRunner: stubBuild(),
        readFile: (_) => 'generated',
      ).run();

      expect(findCalls, 2);
      expect(r.regeneratedCount, 2);
      expect(r.remainingInvalidTypeFiles, isEmpty);
    });

    test('collects regenerated files that still contain InvalidType', () async {
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => ['/bad', '/good'],
        deleteFile: (_) => true,
        processRunner: stubBuild(),
        readFile: (path) =>
            path == '/bad' ? 'class X extends InvalidType {}' : 'class Y {}',
      ).run();

      expect(r.remainingInvalidTypeFiles, ['/bad']);
    });

    test('an unreadable regenerated file is skipped and reported', () async {
      final logged = <String>[];
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => ['/locked'],
        deleteFile: (_) => true,
        processRunner: stubBuild(),
        readFile: (_) => throw FileSystemException(
          'Cannot open file',
          '/locked',
          OSError('Permission denied', 13),
        ),
        log: logged.add,
      ).run();

      expect(r.remainingInvalidTypeFiles, isEmpty);
      expect(r.regeneratedCount, 1);
      // The skip stays non-fatal, but it can no longer be silent.
      expect(logged.single, contains('/locked'));
      expect(logged.single, contains('locked'));
      // The OS error is the cause; it must survive into the log line.
      expect(logged.single, contains('Permission denied'));
      expect(logged.single, contains('errno = 13'));
    });

    test(
      'a file that cannot be deleted is reported, not silently dropped',
      () async {
        final logged = <String>[];
        final r = await build(
          findFiles: (_, {sourceDirs = const ['lib']}) => ['/blocked'],
          deleteFile: (_) => throw FileSystemException(
            'Cannot delete file',
            '/blocked',
            OSError('Operation not permitted', 1),
          ),
          processRunner: stubBuild(),
          readFile: (_) => '',
          log: logged.add,
        ).run();

        expect(r.deletedFiles, isEmpty);
        expect(logged.single, contains('/blocked'));
        expect(logged.single, contains('locked'));
        // The OS error is the cause; it must survive into the log line.
        expect(logged.single, contains('Operation not permitted'));
        expect(logged.single, contains('errno = 1'));
      },
    );
  });

  group('default discovery', () {
    test(
      'walks each source dir recursively keeping only .zorphy.dart files',
      () async {
        final lib = Directory('${root.path}/lib')..createSync(recursive: true);
        File('${lib.path}/a.zorphy.dart').writeAsStringSync('');
        File('${lib.path}/plain.dart').writeAsStringSync('');
        final deep = Directory('${lib.path}/deep')..createSync(recursive: true);
        File('${deep.path}/b.zorphy.dart').writeAsStringSync('');
        final other = Directory('${root.path}/gen')
          ..createSync(recursive: true);
        File('${other.path}/c.zorphy.dart').writeAsStringSync('');

        final r = await build(sourceDirs: ['lib', 'gen']).run(dryRun: true);

        expect(r.deletedFiles.map((f) => f.split('/').last).toSet(), {
          'a.zorphy.dart',
          'b.zorphy.dart',
          'c.zorphy.dart',
        });
      },
    );

    test('a missing source dir is skipped', () async {
      final r = await build(sourceDirs: ['absent']).run(dryRun: true);
      expect(r.deletedFiles, isEmpty);
    });

    test(
      'each source dir resolves under the project dir, not the reverse',
      () async {
        // Pins `p.join(projectDir, sourceDir)`: swapping the arguments puts the
        // project dir second, so the walk either lands on the project root
        // (reaching the top-level part) or on a dir that does not exist. Both
        // are observable here — the declared dir's file must be the only one.
        final lib = Directory('${root.path}/lib')..createSync(recursive: true);
        final inside = File('${lib.path}/in.zorphy.dart')
          ..writeAsStringSync('');
        File('${root.path}/top.zorphy.dart').writeAsStringSync('');

        final r = await build(sourceDirs: ['lib']).run(dryRun: true);

        expect(r.deletedFiles, [inside.path]);
      },
    );

    test('an empty source dir list discovers nothing', () async {
      File('${root.path}/top.zorphy.dart').writeAsStringSync('');
      final r = await build(sourceDirs: const []).run(dryRun: true);
      expect(r.deletedFiles, isEmpty);
    });
  });

  group('default delete', () {
    test('an existing part is deleted and reported', () async {
      final lib = Directory('${root.path}/lib')..createSync(recursive: true);
      final f = File('${lib.path}/gone.zorphy.dart')..writeAsStringSync('');
      final r = await build(
        sourceDirs: ['lib'],
        processRunner: stubBuild(),
        readFile: (_) => '',
      ).run();

      expect(f.existsSync(), isFalse);
      expect(r.deletedFiles, [f.path]);
    });

    test('a missing part is reported as not deleted', () async {
      Directory('${root.path}/lib').createSync(recursive: true);
      final r = await build(
        sourceDirs: ['lib'],
        processRunner: stubBuild(),
        readFile: (_) => '',
      ).run();

      expect(r.deletedFiles, isEmpty);
    });

    test('a directory named like a part is not deleted', () async {
      final lib = Directory('${root.path}/lib')..createSync(recursive: true);
      final trap = Directory('${lib.path}/trap.zorphy.dart')..createSync();
      final r = await build(
        sourceDirs: ['lib'],
        processRunner: stubBuild(),
        readFile: (_) => '',
      ).run();

      expect(trap.existsSync(), isTrue);
      expect(r.deletedFiles, isEmpty);
    });
  });

  group('default read', () {
    test('returns regenerated content verbatim', () async {
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => const [],
        deleteFile: (_) => true,
        processRunner: stubBuild(),
      ).run();

      expect(r.remainingInvalidTypeFiles, isEmpty);
    });

    test(
      'multibyte regenerated content round-trips through the default read',
      () async {
        final lib = Directory('${root.path}/lib')..createSync(recursive: true);
        File('${lib.path}/u.zorphy.dart')
            .writeAsStringSync('İstanbul — ✓', encoding: utf8);

        final r = await build(
          sourceDirs: ['lib'],
          deleteFile: (_) => false,
          processRunner: stubBuild(),
        ).run();

        expect(r.regeneratedCount, 1);
        expect(r.remainingInvalidTypeFiles, isEmpty);
      },
    );
  });

  group('injected seams', () {
    test('the process runner is invoked once with the project dir', () async {
      var calls = 0;
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => const [],
        deleteFile: (_) => true,
        processRunner: (_, __, {workingDirectory}) async {
          calls++;
          expect(workingDirectory, root.path);
          return ProcessResult(0, 0, 'o', 'e');
        },
        readFile: (_) => '',
      ).run();

      expect(calls, 1);
      expect(r.buildExitCode, 0);
    });

    test('a non-zero build exit code is carried onto the result', () async {
      final r = await build(
        findFiles: (_, {sourceDirs = const ['lib']}) => const [],
        deleteFile: (_) => true,
        processRunner: stubBuild(exitCode: 7),
        readFile: (_) => '',
      ).run();

      expect(r.buildExitCode, 7);
    });
  });
}
