// Compile-only test for lib/src/emission/entity_fields_generator.dart.
//
// Split out of entity_fields_generator_test.dart (issue #1441): this is the
// one test in that file that spawns a compiler (`dart pub get` + `dart analyze`
// on a fixture) to prove the emitted class compiles. It is deliberately NOT
// part of the mutation ladder's fast phase — a compiler spawn per mutant is
// exactly the cost that wrongly excluded entity_fields_generator.dart — so it
// lives in its own file that the ladder does not run, while the pure AST
// assertions stay in entity_fields_generator_test.dart and stay in the ladder.
// The fixture (#534) is unchanged: `$$all` must be escaped so the generated
// class compiles.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/entity_fields_generator.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/probe_analysis_options.dart';

ZorphyFieldIr _field(String name, String type, {bool nullable = false}) =>
    ZorphyFieldIr(name: name, type: type, isNullable: nullable);

ZorphyNodeIr _node(
  String className, {
  required ArchetypeKind archetype,
  bool sealedRoot = false,
  bool concreteLeaf = true,
  List<ZorphyFieldIr> fields = const [],
  List<ZorphyNodeIr> superTypes = const [],
  List<ZorphyNodeIr> subTypes = const [],
  List<String> typeParameters = const [],
  List<String> principalKeyFields = const [],
}) {
  return ZorphyNodeIr(
    className: className,
    qualifiedName: 'test.dart#$className',
    cleanName: concreteTypeName(className),
    archetype: archetype,
    isSealedRoot: sealedRoot,
    isAbstractIntermediate: !sealedRoot && !concreteLeaf,
    isConcreteLeaf: concreteLeaf,
    superTypes: superTypes,
    directSubTypes: subTypes,
    allConcreteLeaves: const [],
    discriminatorKey: 'discriminator',
    discriminatorValue: concreteTypeName(className).toLowerCase(),
    fields: fields,
    typeParameters: typeParameters,
    principalKeyFields: principalKeyFields,
  );
}

void main() {
  test(r'escapes $ in emitted field literals (compile-safe)', () async {
    // `$$all` is a legal Dart identifier, but splicing it raw into a
    // single-quoted literal emits `name: '$$all'` — a compile error
    // (`Undefined name 'all'`). The emitter must escape the spliced name so
    // the generated class compiles (issue #534, review finding on PR #484).
    final dollar = _node(
      r'$Packed',
      archetype: ArchetypeKind.entity,
      fields: [_field(r'$$all', 'String')],
    );
    final ir = PolymorphicIr(
      nodes: {dollar.qualifiedName: dollar},
      roots: [dollar],
      diagnostics: const [],
    );
    final code = ZorphyEmitter().emitSpecs(
      const EntityFieldsGenerator().fieldsClasses(ir),
    );
    // The spliced literals carry the escaped form; the raw (unescaped)
    // literal must be gone.
    expect(code, contains(r"name: '\$\$all'"));
    expect(code, contains(r"jsonKey: '\$\$all'"));
    expect(code, contains(r'pointer: Packed.$$allPointer,'));
    expect(code, isNot(contains(r"name: '$$all'")));

    // Finding #4: the property #534 actually cares about is that the
    // generated class compiles — not just that the emitted text looks right.
    final probe = Directory('test/.fields534_analyze').absolute.path;
    Directory(probe).createSync(recursive: true);
    final fixture = Directory(probe).createTempSync('fixture_');
    addTearDown(() {
      final rootDir = fixture.parent;
      if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
    });
    File('${fixture.path}/pubspec.yaml').writeAsStringSync(
      'name: probe_534\n'
      'environment:\n'
      '  sdk: ">=3.11.0 <4.0.0"\n'
      'dependencies:\n'
      '  zorphy_annotation:\n'
      '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
    );
    writeProbeAnalysisOptions(fixture.path);
    Directory('${fixture.path}/lib').createSync();
    File('${fixture.path}/lib/emitted.dart').writeAsStringSync(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n"
      "abstract class Packed {\n"
      r"  String get $$all;"
      '\n'
      r"  Packed copyWith({String? $$all});"
      '\n'
      r"  static const String $$allPointer = '/\$\$all';"
      '\n'
      "}\n\n"
      "$code",
    );
    final pubGet = Process.runSync('dart', [
      'pub',
      'get',
    ], workingDirectory: fixture.path);
    expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
    final analyze = Process.runSync('dart', [
      'analyze',
      '--fatal-infos',
      'lib/emitted.dart',
    ], workingDirectory: fixture.path);
    expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
  });
}
