import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

/// The zorphy package root, located by upward search rather than a relative
/// `Directory.current.parent` lookup. Under `dart test`, `Platform.script` is
/// a compiled kernel dill, not the source file, so the process CWD (the runner
/// sets it to the package root) is the primary seed; the script parent is a
/// fallback for direct `dart run`. Both walk up to `pubspec.yaml` + `lib/zorphy.dart`.
Directory _packageRoot() {
  final seeds = <Directory>[
    Directory.current,
    File.fromUri(Platform.script).parent,
  ];
  for (final seed in seeds) {
    var dir = seed;
    while (true) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          File('${dir.path}/lib/zorphy.dart').existsSync()) {
        return dir;
      }
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
  }
  fail('could not locate the zorphy package root');
}

/// Writes a throwaway package rooted at [root] with the given locked
/// zuraffa_core version and a lib/src/domain/entities output dir.
void writePackage(String root, String coreVersion) {
  Directory(root).createSync(recursive: true);
  File(p.join(root, 'pubspec.yaml')).writeAsStringSync('name: test_pkg\n');
  File(p.join(root, 'pubspec.lock')).writeAsStringSync('''
packages:
  zuraffa_core:
    version: "$coreVersion"
''');
  Directory(p.join(root, 'lib/src/domain/entities'))
      .createSync(recursive: true);
}

void main() {
  // Proof-layer test (fast mutation scope, issue #392 scope C): this test
  // spawns a child `dart` process with a controlled cwd, so it lives in the
  // proof layer (test/release/) rather than test/runtime/, which must stay
  // spawn-free and deterministic for a tractable mutation sweep.
  test(
    'a relative output dir resolves the package root above the cwd',
    () async {
      final root = Directory.systemTemp.createTempSync('zc68rel_');
      addTearDown(() => root.deleteSync(recursive: true));
      writePackage(root.path, '8.0.0-dev.68');

      // The bug: with the cwd inside the package (lib) and a relative output,
      // the parent walk stopped at "." and never saw the root lock, so the
      // gate kept the redundant direct annotation import. Reproduce that exact
      // scenario in a CHILD whose cwd is root/lib (via workingDirectory), so
      // the process-global CWD is never mutated or leaked into concurrent
      // files — the defect this test used to carry.
      final pkgConfig = '${_packageRoot().path}/.dart_tool/package_config.json';
      final runner = File('${root.path}/runner.dart');
      runner.writeAsStringSync('''
import 'dart:io';
import 'package:zorphy/src/cli/entity_creator.dart';
import 'package:zorphy/src/cli/models/entity_config.dart';

Future<void> main() async {
  final creator = EntityCreator(baseOutputDir: 'src/domain/entities');
  final r = await creator.create(
    EntityConfig(
      name: 'CartLine',
      archetype: ZorphyArchetype.entity,
      fields: [FieldDefinition(name: 'id', type: 'String')],
    ),
  );
  if (!r.isSuccess) {
    stderr.writeln(r.error);
    exit(1);
  }
}
''');
      final result = await Process.run('dart', [
        '--packages=$pkgConfig',
        runner.path,
      ], workingDirectory: p.join(root.path, 'lib'));
      expect(
        result.exitCode,
        0,
        reason: 'exitCode=${result.exitCode} stderr=${result.stderr}',
      );
      final source = File(
        p.join(root.path, 'lib/src/domain/entities/cart_line/cart_line.dart'),
      ).readAsStringSync();
      expect(
        source,
        contains("import 'package:zuraffa_core/zuraffa_core.dart';"),
        reason: 'the package root above the cwd must drive the umbrella import',
      );
      expect(
        source,
        isNot(
          contains(
            "import 'package:zorphy_annotation/zorphy_annotation.dart';",
          ),
        ),
      );
    },
  );
}
