import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/cli/models/doctor_result.dart';
import 'package:zorphy/src/cli/services/doctor_service.dart';

/// Mirrored pair for `lib/src/cli/services/doctor_service.dart`
/// (AGENTS.md §3.9, issue #1118): the project-alignment half of the doctor —
/// pubspec dependency + build.yaml config + generated parts — reported with
/// exact fix hints.
///
/// The pubspec.yaml / build.yaml are real files in a temp projectDir (the
/// service reads project config from disk); the generated-file seams are
/// injected so the build step never spawns a real subprocess.
void main() {
  late Directory root;

  setUp(() {
    root = Directory.systemTemp.createTempSync('doctor1596');
  });

  tearDown(() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  /// Writes [pubspec] / [buildYaml] into [root] and builds a service wired to
  /// the given seams.
  DoctorService build({
    String? pubspec,
    String? buildYaml,
    FindGeneratedFilesFunction? findFiles,
    DeleteFileFunction? deleteFile,
    DoctorProcessRunner? processRunner,
    ReadFileFunction? readFile,
    void Function(String message)? log,
  }) {
    if (pubspec != null) {
      File('${root.path}/pubspec.yaml').writeAsStringSync(pubspec);
    }
    if (buildYaml != null) {
      File('${root.path}/build.yaml').writeAsStringSync(buildYaml);
    }
    return DoctorService(
      projectDir: root.path,
      findFiles: findFiles,
      deleteFile: deleteFile,
      processRunner: processRunner,
      readFile: readFile,
      log: log,
    );
  }

  const depHint =
      "Add 'zorphy_annotation' to dependencies or dev_dependencies in pubspec.yaml";

  group('project alignment', () {
    test('reports healthy status when pubspec, build.yaml, and generated parts align', () async {
      final logs = <String>[];
      final r = await build(
        pubspec: '''
name: sample
dependencies:
  zorphy_annotation: ^3.11.8
dev_dependencies:
  build_runner: ^2.17.1
''',
        buildYaml: r'''
          targets:
            $default:
              builders:
                zorphy:zorphy:
                  enabled: true
        ''',
        findFiles: (_, {sourceDirs = const ['lib']}) => const [
          '/lib/a.zorphy.dart',
        ],
        deleteFile: (_) => true,
        processRunner: (_, _, {workingDirectory}) async =>
            ProcessResult(0, 0, '', ''),
        readFile: (_) => 'class A {}\n',
        log: logs.add,
      ).run();

      expect(r.health, DoctorHealth.healthy);
      expect(r.buildExitCode, 0);
      expect(r.remainingInvalidTypeFiles, isEmpty);
      // an aligned project produces no fix hints
      expect(logs, isEmpty);
    });

    test('flags stale generated part and missing zorphy_annotation dependency with exact fix hint', () async {
      final logs = <String>[];
      final r = await build(
        // no zorphy_annotation dependency, and an unparseable build.yaml
        pubspec: '''
name: sample
dependencies:
  path: ^1.9.0
''',
        buildYaml: 'targets: [unclosed\n',
        findFiles: (_, {sourceDirs = const ['lib']}) => const [
          '/lib/stale.zorphy.dart',
        ],
        deleteFile: (_) => true,
        // the build fails: the stale part does not regenerate cleanly
        processRunner: (_, _, {workingDirectory}) async =>
            ProcessResult(0, 1, 'build failed', ''),
        readFile: (_) => 'class A extends InvalidType {}\n',
        log: logs.add,
      ).run();

      // the missing dependency is flagged with the exact fix hint
      expect(
        logs,
        contains(depHint),
        reason: 'the missing zorphy_annotation dependency must carry the exact fix hint',
      );
      // the unparseable build.yaml is flagged
      expect(logs, anyElement(contains('build.yaml does not parse')));
      // the stale generated part is flagged
      expect(logs, anyElement(contains('stale generated part')));
      // and the result is unhealthy (the build failed)
      expect(r.health, DoctorHealth.unhealthy);
      expect(r.buildExitCode, 1);
    });
  });
}
