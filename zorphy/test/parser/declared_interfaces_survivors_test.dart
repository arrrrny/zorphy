// Survivor kills for `HierarchyResolver._declaredInterfaces` (issue #864).
//
// The gate measured ten undetected mutants in the implements-clause handling:
// the archetype-skip guard, the `kind == intent` gate, both halves of the
// `named != null && hasMembers` test, the unit scan that preserves source
// spelling, the nested type-argument recursion and the `Object` supertype
// filter. Each test below pins one arm by its observable result — the emitted
// `declaredInterfaces` list and the ZORPHY_E006 diagnostic — not by reaching
// into the private helpers.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Writes [sources] into a fresh temp directory, resolves `nodes.dart` and
/// returns the IR for the whole library.
Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = Directory('test/.declared_interfaces_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// The diagnostic codes, so a failure names the code rather than an index.
List<String> _codes(PolymorphicIr ir) =>
    ir.diagnostics.map((d) => d.code.name).toList();

void main() {
  group('declaredInterfaces survivor kills (#864)', () {
    test('an interface that is itself a Zorphy archetype is not emitted', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            """
part 'nodes.zorphy.dart';

@ZorphyState()
abstract class \$Ui {}

@ZorphyState()
abstract class \$Dialog implements \$Ui {}
""",
      });

      // `$Ui` carries an archetype annotation, so the resolver skips it rather
      // than listing it as a contract the generated intent must satisfy.
      expect(ir.rootFor('Ui')!.declaredInterfaces, isEmpty);
      expect(
        ir.rootFor('Dialog')?.declaredInterfaces ?? const <String>[],
        isNot(contains(r'$Ui')),
      );
    });

    test('a NON-intent archetype keeps a generic member-declaring interface '
        'and emits no E006', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            """
part 'nodes.zorphy.dart';

abstract class Holder<T> {
  T get value;
}

@ZorphyValue()
abstract class \$Money<T> implements Holder<T> {
  int get cents;
}
""",
      });

      // Only an intent has to prove conformance, so the E006 drop is an intent
      // rule: a value type keeps the interface it declared.
      expect(ir.rootFor('Money')!.declaredInterfaces, ['Holder<T>']);
      expect(_codes(ir), isNot(contains('e006InterfaceTypeParameter')));
    });

    test('a type parameter nested in a type argument is found', () async {
      final ir = await _resolve({
        'nodes.dart':
            '$_annotationImport'
            """
part 'nodes.zorphy.dart';

abstract class Holder<T> {
  T get value;
}

@ZorphyIntent(replaySafe: true)
abstract class \$Box<T> implements Holder<List<T>> {}
""",
      });

      // #1452 removed the stale E006 member-drop: `Holder<List<T>>` names the
      // declaration's own `T` one level down but is satisfiable now, so kept.
      expect(ir.rootFor('Box')!.declaredInterfaces, ['Holder<List<T>>']);
      expect(_codes(ir), isNot(contains('e006InterfaceTypeParameter')));
    });

    test(
      'an interface with members that names no own type parameter is kept',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              """
part 'nodes.zorphy.dart';

abstract class Plain {
  int get size;
}

@ZorphyIntent(replaySafe: true)
abstract class \$Box<T> implements Plain {}
""",
        });

        // Members alone are not the E006 trigger — the interface must also name
        // the declaration's own type parameter.
        expect(ir.rootFor('Box')!.declaredInterfaces, ['Plain']);
        expect(_codes(ir), isNot(contains('e006InterfaceTypeParameter')));
      },
    );

    test(
      'a marker interface stays even though Object declares members',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              """
part 'nodes.zorphy.dart';

abstract class Marker<T> {}

@ZorphyIntent(replaySafe: true)
abstract class \$Box<T> implements Marker<T> {}
""",
        });

        // `Object`'s members are not the declaration's members: a marker interface
        // is safe to emit, so it is neither dropped nor reported.
        expect(ir.rootFor('Box')!.declaredInterfaces, ['Marker<T>']);
        expect(_codes(ir), isNot(contains('e006InterfaceTypeParameter')));
      },
    );

    test(
      'the source spelling survives when the unit declares other classes',
      () async {
        final ir = await _resolve({
          'nodes.dart':
              '$_annotationImport'
              """
import 'contracts.dart' as k;

part 'nodes.zorphy.dart';

class Unrelated {}

@ZorphyIntent(replaySafe: true)
abstract class \$Load implements k.KernelContract {
  String get sku;
}
""",
          'contracts.dart': '''
abstract class KernelContract {
  bool get replaySafe;
}
''',
        });

        // The prefixed spelling is what the user wrote; the scan must find the
        // declaration even though it is not the unit's first.
        expect(ir.rootFor('Load')!.declaredInterfaces, ['k.KernelContract']);
      },
    );
  });
}
