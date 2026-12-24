import 'dart:io';

import 'package:build/build.dart';
import 'package:test/test.dart';
import 'package:zorphy/builder.dart';

/// The package root, located by walking up from the working directory and the
/// script directory to the nearest ancestor holding the package manifest and
/// barrel, rather than reading `lib/zorphy.dart` through one cwd-relative path —
/// a concurrent suite may change the working directory (see #1304), so the root
/// is located by search instead of assumed.
Directory _packageRoot() {
  final seeds = <Directory>[
    File.fromUri(Platform.script).parent,
    Directory.current,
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

void main() {
  test('empty builder options construct the shared-part builder', () {
    expect(zorphyBuilder(BuilderOptions(const {})), isA<Builder>());
  });

  test('unsupported builder options fail instead of being ignored', () {
    expect(
      () => zorphyBuilder(
        BuilderOptions(const {
          'plugins': ['package:example/plugin.dart'],
        }),
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('the public barrel does not export the dead generator', () {
    final source = File('${_packageRoot().path}/lib/zorphy.dart')
        .readAsStringSync();
    expect(source, isNot(contains('zorphy_generator.dart')));
  });

  // Spawns a JIT compile of the CLI, whose wall time tracks host load, not the
  // code under test: the 30 s default is not enough while the rest of the
  // suite holds the box.
  test('the CLI rejects the removed dry-run flag', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/zorphy_cli.dart',
      'build',
      '--dry-run',
    ]);
    final output = '${result.stdout}${result.stderr}';
    expect(result.exitCode, isNot(0));
    expect(output, contains('dry-run'));
  }, timeout: const Timeout(Duration(minutes: 2)));
}
