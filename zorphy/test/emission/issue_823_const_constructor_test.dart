// Regression tests for issue #823: a `@Zorphy*` spec that declares a `const`
// unnamed constructor must generate that constructor on the concrete class too.
//
// The defect: a spec declaring `const $ZfaRoute({required this.path, ...})`
// generates a concrete class with NO const constructor at all — only
// `fromTrusted(...)`, which drops `const` for any class holding a collection
// field because it snapshots it (`middleware = List<Type>.of(middleware)`).
// An archetype with no const constructor cannot be used in any const context,
// and the context that bites is `Dart annotations must be const-constructible`:
// a zorphy value cannot decorate a class, which is the blocker that keeps
// `zuraffa_core`'s `ZfaRoute` hand-written.
//
// The contract these tests pin (issue #823, Proposal):
//  * a spec `const` UNNAMED constructor is mirrored onto the concrete class —
//    name, requiredness and default values included — as a second constructor
//    beside the snapshotting `fromTrusted`, which is unchanged;
//  * the mirrored constructor is a plain field-formal (`this.middleware`), so
//    it never snapshots and stays `const` — a const list literal is already
//    immutable;
//  * it is emitted ONLY when the parameter list can initialize every final
//    field (an omitted field would leave an uninitialized final, and a name
//    that is not a field would not compile) — otherwise the class keeps
//    exactly today's output, so a spec that declares no const constructor
//    generates byte-identical code.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import '../support/probe_analysis_options.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [sources] and composes its v3 fragment, returning the IR and the
/// emitted source.
Future<(PolymorphicIr, String)> _compose(Map<String, String> sources) async {
  final root = Directory('test/.issue823_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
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
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return (ir, composed);
}

String _tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// Creates a probe package depending on this checkout's annotations, writes
/// [files] under `lib/`, and returns the fixture path.
Directory _probe(Map<String, String> files) {
  final probe = Directory('test/.issue823_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_823\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: '
    '${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}'
    '\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  for (final entry in files.entries) {
    File('${fixture.path}/lib/${entry.key}').writeAsStringSync(entry.value);
  }
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: fixture.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  return fixture;
}

/// The issue's own example shape: a value with a scalar, a nullable scalar and
/// a collection, its `const` unnamed constructor defaulting the collection.
const _routeShape =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $ZfaRoute {
  final String path;
  final String? name;
  final List<Type> middleware;

  const $ZfaRoute({
    required this.path,
    this.name,
    this.middleware = const <Type>[],
  });
}
''';

void main() {
  group(
    '#823 the spec const constructor is mirrored onto the concrete class',
    () {
      test(
        'named const constructor: names, requiredness and defaults',
        () async {
          final (_, out) = await _compose({'nodes.dart': _routeShape});
          expect(
            _tight(out),
            contains(
              'constZfaRoute({requiredthis.path,this.name,'
              'this.middleware=const<Type>[]});',
            ),
            reason:
                r'the spec `const $ZfaRoute({required this.path, this.name, '
                'this.middleware = const <Type>[]})` is mirrored parameter for '
                'parameter, field-formal and default included',
          );
        },
      );

      test(
        'fromTrusted keeps its defensive snapshot alongside the const ctor',
        () async {
          final (_, out) = await _compose({'nodes.dart': _routeShape});
          final tight = _tight(out);
          expect(
            tight,
            contains(
              'ZfaRoute.fromTrusted({requiredthis.path,this.name,'
              'requiredList<Type>middleware})',
            ),
            reason: 'the boundary decoder still takes every field, required',
          );
          expect(
            tight,
            contains('middleware=List<Type>.of(middleware)'),
            reason:
                'fromTrusted still snapshots the collection it is handed: the '
                'const ctor is the opt-in, not a replacement',
          );
        },
      );

      test('positional const constructor mirrors required and optional '
          'positionals', () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Measure {
  final int amount;
  final String unit;

  const $Measure(this.amount, [this.unit = 'px']);
}
''',
        });
        expect(
          _tight(out),
          contains("constMeasure(this.amount,[this.unit='px']);"),
          reason: 'a positional spec constructor mirrors as positional',
        );
      });
    },
  );

  group('#823 a spec that does not declare one keeps today\'s output', () {
    test('no spec constructor at all emits no const constructor', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Ticket {
  String get id;
  int get seats;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constTicket(')),
        reason:
            'opt-in by construction: nothing is added to a spec that '
            'declares no const constructor',
      );
    });

    test('a const constructor that omits a field emits none (an omitted '
        'final would not compile)', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Partial {
  final String id;
  final String label;

  const $Partial({required this.id});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constPartial(')),
        reason:
            'the parameter list cannot initialize `label`, so the '
            'concrete class keeps only `fromTrusted`',
      );
    });

    test('a parameter that names no field emits none', () async {
      // The analyzer reports a field formal and a plain parameter under the
      // same `name`, so this shape is what actually tells them apart: `text`
      // has no storage to initialize, and a mirrored `this.text` would not
      // compile. The spec's own initializer (`label = text`) is a transform
      // the mirrored constructor cannot reproduce, so nothing is emitted.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Drifted {
  final String id;
  final String label;

  const $Drifted({required this.id, required String text}) : label = text;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constDrifted(')),
        reason:
            '`text` names no field, so the parameter list cannot initialize '
            'the class; the concrete class is unchanged',
      );
    });

    test('a const NAMED constructor is not the unnamed one', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Named {
  final String id;

  const $Named.fromSpec({required this.id});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constNamed(')),
        reason:
            'only the UNNAMED const constructor is mirrored; a named one '
            'is the spec\'s own business',
      );
    });

    test('a non-const unnamed constructor is not mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Mutable {
  final String id;

  $Mutable({required this.id});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constMutable(')),
        reason:
            'the spec constructor is not const, so the concrete class '
            'gains nothing',
      );
    });

    test('a fieldless spec keeps exactly one const constructor', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Empty {
  const $Empty();
}
''',
      });
      // Count DECLARATIONS (a member indented two spaces), not uses: the
      // mock seeder also returns `const Empty()` from a static method.
      final declarations = RegExp(r'\n  const Empty\(\);')
          .allMatches(out)
          .length;
      expect(
        declarations,
        1,
        reason:
            'the fieldless class already emits `const Empty();` — '
            r'mirroring `const $Empty()` must not add a duplicate',
      );
    });
  });

  group('#823 the generated const constructor is usable where const is '
      'required', () {
    test(
      'a caller can build it in a const context and as an annotation',
      () async {
        final (_, body) = await _compose({'nodes.dart': _routeShape});
        final fixture = _probe({
          'emitted.dart': "$_annotationImport\n$body",
          'caller.dart':
              "import 'emitted.dart';\n"
              // The issue's acceptance: `const ZfaRoute(path: '/x')` compiles.
              "const ZfaRoute route = ZfaRoute(path: '/x');\n"
              // And the reason the issue exists: an annotation must be
              // const-constructible.
              "@ZfaRoute(path: '/y', middleware: <Type>[int])\n"
              'class Decorated {}\n'
              'void main() {\n'
              "  if (route.path != '/x') throw StateError('path lost');\n"
              '  if (route.middleware.isNotEmpty) {\n'
              "    throw StateError('the const default was dropped');\n"
              '  }\n'
              '  if (Decorated().runtimeType != Decorated) {\n'
              "    throw StateError('unreachable');\n"
              '  }\n'
              '}\n',
        });
        final analyze = Process.runSync('dart', [
          'analyze',
          '--fatal-infos',
          'lib',
        ], workingDirectory: fixture.path);
        expect(
          analyze.exitCode,
          0,
          reason: '${analyze.stdout}${analyze.stderr}',
        );
        final run = Process.runSync('dart', [
          'run',
          'lib/caller.dart',
        ], workingDirectory: fixture.path);
        expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
      },
      timeout: const Timeout(Duration(minutes: 6)),
    );
  });
}
