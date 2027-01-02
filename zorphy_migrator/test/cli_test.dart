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
    int spanStart = 0,
    int spanEnd = 0,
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
    spanStart: spanStart,
    spanEnd: spanEnd,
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

    test('a generated shared part file is skipped', () async {
      // A generation banner above `part of` marks it generated: it is skipped,
      // leaving nothing migratable (analysis error). A hand-written part with
      // no banner is NOT skipped (see the next test) — issue #1459.
      write(
        'shared.part.dart',
        '// @generated\npart of "library.dart";\nclass User {}\n',
      );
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

  group('file discovery safety', () {
    Future<List<String>> collected() async {
      final seen = <String>[];
      final cli = MigratorCli(
        detectModels: (files) async {
          seen.addAll(files);
          return const [];
        },
      );
      await cli.run(['migrate', root.path]);
      return seen;
    }

    test('pruned directories are never scanned', () async {
      final user = write('src/user.dart', 'class User {}\n');
      for (final dir in ['.git', '.dart_tool', 'build', '_br_']) {
        write('$dir/skip.dart', 'class Skip {}\n');
      }
      expect(await collected(), [user]);
    });

    test('a link cycle under _br_ is never walked', () async {
      final user = write('src/user.dart', 'class User {}\n');
      final nested = Directory(p.join(root.path, '_br_', 'nested'))
        ..createSync(recursive: true);
      File(p.join(nested.path, 'skip.dart'))
          .writeAsStringSync('class Skip {}\n');
      // The recursive walk this replaced followed this link forever: the
      // cycle is only harmless if `_br_` is pruned before it is descended.
      Link(p.join(nested.path, 'loop')).createSync(root.path);
      expect(await collected(), [user]);
    }, skip: Platform.isWindows ? 'symlinks need privileges' : false);

    test('symlinks out of the target root are not followed', () async {
      final outside = Directory.systemTemp.createTempSync('migrator_outside_');
      addTearDown(() => outside.deleteSync(recursive: true));
      File(p.join(outside.path, 'secret.dart'))
          .writeAsStringSync('class Secret {}\n');
      final user = write('src/user.dart', 'class User {}\n');
      Link(p.join(root.path, 'escape')).createSync(outside.path);
      Link(p.join(root.path, 'secret.dart'))
          .createSync(p.join(outside.path, 'secret.dart'));
      expect(await collected(), [user]);
    }, skip: Platform.isWindows ? 'symlinks need privileges' : false);

    test('a symlink cycle does not loop or duplicate the walk', () async {
      final user = write('src/user.dart', 'class User {}\n');
      Link(p.join(root.path, 'src', 'loop')).createSync(root.path);
      expect(await collected(), [user]);
    }, skip: Platform.isWindows ? 'symlinks need privileges' : false);

    test(
      'a nested block comment in a file header is stripped without error',
      () async {
        // Covers the nested-block-comment increment in _stripLeadingTrivia
        // (cli.dart 407-408): a `/* ... /* ... */ ... */` in the leading
        // trivia of a scanned file.
        final user = write('src/user.dart', 'class User {}\n');
        final nested = write(
          'src/nested.dart',
          '/* outer /* inner */ still outer */\nclass Nested {}\n',
        );
        expect(await collected(), containsAll([user, nested]));
      },
    );

    test(
      'an unreadable subdirectory is skipped and an unreadable file is kept',
      () async {
        // Covers the walk's unreadable-directory `continue` (cli.dart 333)
        // and the removeWhere's unreadable-file `return false` keep
        // (cli.dart 362): a chmod-000 subdirectory is skipped while a
        // chmod-000 .dart file is still collected (conservative keep).
        final user = write('src/user.dart', 'class User {}\n');
        final locked = Directory(p.join(root.path, 'locked'))..createSync();
        File(p.join(locked.path, 'secret.dart'))
            .writeAsStringSync('class Secret {}\n');
        Process.runSync('chmod', ['000', locked.path]);
        addTearDown(() => Process.runSync('chmod', ['700', locked.path]));
        final lockedFile = write('src/lockedfile.dart', 'class Locked {}\n');
        Process.runSync('chmod', ['000', lockedFile]);
        addTearDown(() => Process.runSync('chmod', ['600', lockedFile]));
        final files = await collected();
        expect(files, contains(user)); // readable kept
        expect(files, contains(lockedFile)); // unreadable file kept (362)
        expect(
          files,
          isNot(
            contains(p.join(locked.path, 'secret.dart')),
          ), // unreadable dir skipped (333)
        );
      },
      skip: _runsAsRoot ? 'root ignores directory permissions' : false,
    );
  });

  group('part of detection', () {
    Future<List<String>> collected() async {
      final seen = <String>[];
      final cli = MigratorCli(
        detectModels: (files) async {
          seen.addAll(files);
          return const [];
        },
      );
      await cli.run(['migrate', root.path]);
      return seen;
    }

    test(
      'a hand-written part with leading comments is kept, not skipped',
      () async {
        // Issue #1459: the blanket `part of` skip dropped hand-written parts
        // holding real models. Only generated parts (banner above `part of`)
        // are skipped, so this one is collected and scanned.
        write('user.dart', 'class User {}\n');
        final shared = write(
          'shared.dart',
          '// Copyright header\n// second line\n\n/* block\n   comment */\n'
              'part of "library.dart";\nclass A {}\n',
        );
        expect(await collected(), contains(shared));
      },
    );

    test('nested block comments in leading trivia are handled', () async {
      // Nested /* */ inside a block comment must not terminate the trivia
      // strip early (the depth counter keeps scanning to the matching close).
      write('user.dart', 'class User {}\n');
      final shared = write(
        'shared.dart',
        '/* outer /* inner */ still outer */\n'
            'part of "library.dart";\nclass A {}\n',
      );
      expect(await collected(), contains(shared));
    });

    test('a generated part with leading comments is still skipped', () async {
      // The banner survives the leading-trivia strip, so a generated part is
      // still skipped even with comments above `part of`.
      write('user.dart', 'class User {}\n');
      final generated = write(
        'generated.dart',
        '// Copyright header\n// GENERATED CODE - DO NOT EDIT\n\n'
            'part of "library.dart";\nclass A {}\n',
      );
      expect(await collected(), isNot(contains(generated)));
    });

    test('a large source file is not dropped by the bounded probe', () async {
      final large = write(
        'large.dart',
        'class Large {\n${'  // filler line\n' * 5000}}\n',
      );
      expect(await collected(), contains(large));
    });

    test(
      'the header probe is bounded: part of beyond the cap is not read',
      () async {
        write('user.dart', 'class User {}\n');
        // 64 KiB of leading comment: far past any small header cap.
        final padding = '// ${'x' * 65536}\n';
        final late = write(
          'late_part.dart',
          '${padding}part of "library.dart";\nclass Late {}\n',
        );
        // Conservative fallback: an undecided probe keeps the file in the
        // scan instead of silently shrinking the evidence set.
        expect(await collected(), contains(late));
      },
    );
  });

  group('apply', () {
    test(
      '--apply rewrites the file atomically and leaves no temp file',
      () async {
        final source = 'class User {}\n';
        final file = write('user.dart', source);
        final cli = cliReturning([
          model(filePath: file, spanStart: 0, spanEnd: source.length),
        ]);
        expect(
          await cli.run(['migrate', root.path, '--apply']),
          MigratorCli.exitClean,
        );
        expect(File(file).readAsStringSync(), isNot(source));
        expect(
          root
              .listSync()
              .whereType<File>()
              .map((f) => p.basename(f.path))
              .toList(),
          ['user.dart'],
        );
      },
    );

    test('a preparation failure leaves every file untouched', () async {
      final source = 'class User {}\n';
      final file = write('user.dart', source);
      final missing = p.join(root.path, 'missing.dart');
      final cli = cliReturning([
        model(filePath: file, spanStart: 0, spanEnd: source.length),
        model(name: 'Gone', filePath: missing),
      ]);
      await expectLater(
        cli.run(['migrate', root.path, '--apply']),
        throwsA(isA<FileSystemException>()),
      );
      expect(File(file).readAsStringSync(), source);
    });

    test('a write failure mid-apply leaves every file untouched', () async {
      final firstSource = 'class First {}\n';
      final first = write('first.dart', firstSource);
      final secondSource = 'class Second {}\n';
      final second = write('blocked/second.dart', secondSource);
      final blocked = Directory(p.join(root.path, 'blocked'));
      Process.runSync('chmod', ['500', blocked.path]);
      addTearDown(() => Process.runSync('chmod', ['700', blocked.path]));
      final cli = cliReturning([
        model(filePath: first, spanStart: 0, spanEnd: firstSource.length),
        model(
          name: 'Second',
          filePath: second,
          spanStart: 0,
          spanEnd: secondSource.length,
        ),
      ]);
      expect(
        await cli.run(['migrate', root.path, '--apply']),
        MigratorCli.exitAnalysisError,
        reason: 'the failure is reported through the exit-code contract',
      );
      expect(File(first).readAsStringSync(), firstSource);
      expect(File(second).readAsStringSync(), secondSource);
    }, skip: _runsAsRoot ? 'root ignores directory permissions' : false);

    test('--apply keeps the original permission bits', () async {
      final source = 'class User {}\n';
      final file = write('user.dart', source);
      Process.runSync('chmod', ['600', file]);
      final cli = cliReturning([
        model(filePath: file, spanStart: 0, spanEnd: source.length),
      ]);
      expect(
        await cli.run(['migrate', root.path, '--apply']),
        MigratorCli.exitClean,
      );
      expect(File(file).statSync().mode & 0xFFF, 0x180); // 0600
    }, skip: Platform.isWindows ? 'POSIX permissions' : false);

    test('--apply writes through a symlink instead of replacing it', () async {
      final source = 'class User {}\n';
      final target = write('real.dart', source);
      final link = Link(p.join(root.path, 'link.dart'))..createSync(target);
      final cli = cliReturning([
        model(filePath: link.path, spanStart: 0, spanEnd: source.length),
      ]);
      expect(
        await cli.run(['migrate', root.path, '--apply']),
        MigratorCli.exitClean,
      );
      expect(
        FileSystemEntity.typeSync(link.path, followLinks: false),
        FileSystemEntityType.link,
      );
      expect(File(target).readAsStringSync(), isNot(source));
    }, skip: Platform.isWindows ? 'symlinks need privileges' : false);
  });
}

/// Whether the test process runs as root: a mode-000 file stays readable
/// then, so the permission-based pruning assertion cannot hold.
final bool _runsAsRoot = () {
  try {
    return Process.runSync('id', ['-u']).stdout.toString().trim() == '0';
  } on ProcessException {
    return false;
  }
}();
