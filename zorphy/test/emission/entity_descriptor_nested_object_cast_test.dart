// Regression for arrrrny/zorphy#1765: the nested-chain write bridge
// (`_nestedChainSet` in `entity_descriptor_generator.dart`) emitted a literal
// `value as <leafType>` cast with no narrowing check, so a leaf declared
// `Object?` produced `value as Object?` — an unnecessary cast that fails
// `dart analyze --fatal-infos` (unnecessary_cast) on the generated part.
//
// The test builds a throwaway package through the real zorphy pipeline with a
// nullable self-referencing container carrying an `Object?` leaf and a `String`
// leaf, then asserts the generated part:
//   - does NOT contain `as Object?`  (the bug — red before the fix),
//   - still contains `as String`    (the fix is type-targeted, not a blanket
//     suppression — a narrowing cast to a non-top type is still emitted).
// leaf is still emitted).
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'a nested Object? leaf is not cast; a nested String leaf still is (#1765)',
    timeout: const Timeout(Duration(minutes: 6)),
    () {
      final probeParent = Directory('test/.issue_1765_$pid')
        ..createSync(recursive: true);
      final probe = probeParent.createTempSync('issue_1765_').absolute;
      addTearDown(() {
        final rootDir = probe.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });

      final annotationRoot = Directory.current.parent.uri
          .resolve('zorphy_annotation/')
          .toFilePath();
      final zorphyRoot = Directory.current.uri.toFilePath();

      File('${probe.path}/pubspec.yaml').writeAsStringSync(
        'name: nested_object_cast_probe\n'
        'environment:\n'
        '  sdk: ">=3.13.0 <4.0.0"\n'
        'dependencies:\n'
        '  zorphy_annotation:\n'
        '    path: $annotationRoot\n'
        'dev_dependencies:\n'
        '  zorphy:\n'
        '    path: $zorphyRoot\n'
        '  build: ">=4.0.4 <6.0.0"\n'
        '  build_runner: ^2.17.2\n',
      );
      File('${probe.path}/pubspec_overrides.yaml').writeAsStringSync(
        'dependency_overrides:\n'
        '  zorphy_annotation:\n'
        '    path: $annotationRoot\n',
      );
      File('${probe.path}/build.yaml').writeAsStringSync(
        'targets:\n'
        '  \$default:\n'
        '    builders:\n'
        '      zorphy:zorphy:\n'
        '        enabled: true\n'
        '        generate_for:\n'
        '          - lib/**\n'
        '      source_gen|combining_builder:\n'
        '        enabled: false\n',
      );
      Directory('${probe.path}/lib').createSync();
      File('${probe.path}/lib/model.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
        "part 'model.zorphy.dart';\n\n"
        '@ZorphyEntity(principalKey: #id)\n'
        'abstract class \$Node {\n'
        '  String get id;\n'
        '  String get name;\n'
        '  Object? get meta;\n'
        '  \$Node? get parent;\n'
        '}\n',
      );

      final pubGet = Process.runSync('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: probe.path);
      expect(
        pubGet.exitCode,
        0,
        reason: 'dart pub get failed:\n${pubGet.stdout}\n${pubGet.stderr}',
      );

      final build = Process.runSync('dart', [
        'run',
        'build_runner',
        'build',
        '--delete-conflicting-outputs',
      ], workingDirectory: probe.path);
      expect(
        build.exitCode,
        0,
        reason: 'build_runner failed:\n${build.stdout}\n${build.stderr}',
      );

      final part = File('${probe.path}/lib/model.zorphy.dart');
      expect(part.existsSync(), isTrue, reason: 'generated part missing');
      final generated = part.readAsStringSync();

      // The bug: the nested `/parent/meta` setter emitted `value as Object?`.
      expect(
        generated,
        isNot(contains('as Object?')),
        reason:
            'the nested bridge for the Object? leaf `/parent/meta` emitted an '
            'unnecessary `value as Object?` cast (#1765)',
      );

      // Targeted suppression: the nested `/parent/name` setter still narrows to
      // String — the fix must not blanket-suppress every cast.
      expect(
        generated,
        contains('as String'),
        reason:
            'the nested `/parent/name` setter should still cast to String '
            '(a narrowing cast to a non-top type is not unnecessary)',
      );
    },
  );
}
