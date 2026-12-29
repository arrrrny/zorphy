// Compiler-spawning test for the `<Entity>Fields` emitter (issue #247).
//
// Split out of entity_fields_generator_test.dart (issue #1441): the pure AST
// assertions about `$`-escaping live there and run on the fast ladder; this
// file owns the one thing that needs a real compiler — writing the emitted
// class into a throwaway package and running `dart pub get` + `dart analyze
// --fatal-infos` on it. It is a slow rung (last in the ladder), never part of
// the fast pure-unit pass, so mutating `EntityFieldsGenerator` does not make
// every mutant pay a full analyzer resolution.
//
// It re-covers issue #534: the emitted class for a `$`-bearing field name must
// actually compile, not merely look escaped.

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
  List<ZorphyFieldIr> fields = const [],
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'discriminator',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  fields: fields,
  typeParameters: const [],
  principalKeyFields: const [],
);

void main() {
  group('EntityFieldsGenerator — the emitted class compiles (issue #534)', () {
    test(r'a $ -bearing field name emits a class that analyzes clean', () async {
      // Finding #4: the property #534 actually cares about is that the
      // generated class compiles — not just that the emitted text looks right.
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
  });
}