// E2E: nested fieldByPath slash pointer resolves (PR #1509 review).
// Moved out of test/runtime/ (the zero-spawn mutation scope) — this test spawns
// build_runner, which is mutation-intractable and does not belong in the scope.
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('a nested fieldByPath slash pointer resolves (PR #1509 review)', () {
    final probeParent = Directory('test/.issue_1509_$pid')
      ..createSync(recursive: true);
    final probe = probeParent.createTempSync('issue_1509_').absolute;
    addTearDown(() {
      final rootDir = probe.parent;
      if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
    });

    final annotationRoot = Directory.current.parent.uri
        .resolve('zorphy_annotation/')
        .toFilePath();
    final zorphyRoot = Directory.current.uri.toFilePath();

    File('${probe.path}/pubspec.yaml').writeAsStringSync(
      'name: nested_pointer_probe\n'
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
      '          - lib/**\n',
    );
    Directory('${probe.path}/lib').createSync();
    Directory('${probe.path}/bin').createSync();
    File('${probe.path}/lib/model.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
      "part 'model.zorphy.dart';\n\n"
      '@ZorphyEntity(principalKey: #id)\n'
      'abstract class \$Order {\n'
      '  String get id;\n\n'
      "  @ZorphyField(wireName: 'shipWire')\n"
      '  \$Address get shipping;\n'
      '}\n\n'
      '@ZorphyEntity(principalKey: #id)\n'
      'abstract class \$Address {\n'
      '  String get id;\n'
      '  String get city;\n'
      '}\n',
    );
    File('${probe.path}/bin/main.dart').writeAsStringSync('''
import 'dart:io';

import 'package:nested_pointer_probe/model.dart';

void main() {
  final order = Order.fromTrusted(
    id: 'o1',
    shipping: Address.fromTrusted(id: 'a1', city: 'Springfield'),
  );

  final dartField = Order.descriptor.fieldByPath('/shipping/city');
  if (dartField == null) {
    print('FAIL: fieldByPath(/shipping/city) returned null');
    exit(1);
  }
  if (dartField.name != 'city') {
    print('FAIL: fieldByPath(/shipping/city) resolved to "\${dartField.name}"');
    exit(1);
  }
  if (dartField.getValue!(order) != 'Springfield') {
    print('FAIL: nested city was "\${dartField.getValue!(order)}"');
    exit(1);
  }

  final wireField = Order.descriptor.fieldByPath('/shipWire/city');
  if (wireField == null) {
    print('FAIL: fieldByPath(/shipWire/city) returned null');
    exit(1);
  }
  if (wireField.getValue!(order) != 'Springfield') {
    print('FAIL: wire nested city was "\${wireField.getValue!(order)}"');
    exit(1);
  }

  print('NESTED SLASH POINTER RESOLVES: OK');
}
''');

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

    final run = Process.runSync('dart', [
      'run',
      'bin/main.dart',
    ], workingDirectory: probe.path);
    expect(
      run.exitCode,
      0,
      reason: 'nested pointer resolution failed:\n${run.stdout}\n${run.stderr}',
    );
    expect(
      run.stdout.toString(),
      contains('NESTED SLASH POINTER RESOLVES: OK'),
    );
  });
}
