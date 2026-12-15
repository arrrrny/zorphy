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
  addTearDown(() {
    final rootDir = fixture.parent;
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
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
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
      test('unnamed const constructor with named parameters: names, '
          'requiredness and defaults', () async {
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
      });

      test(
        'fromTrusted keeps its defensive snapshot alongside the const ctor',
        () async {
          final (_, out) = await _compose({'nodes.dart': _routeShape});
          final tight = _tight(out);
          expect(
            tight,
            contains(
              'ZfaRoute.fromTrusted({requiredthis.path,this.name,'
              'List<Type>middleware=const<Type>[]})',
            ),
            reason:
                'the boundary decoder still takes every field, and since '
                '#1018 the declared default rides on it (a defaulted field is '
                'optional, not required)',
          );
          expect(
            tight,
            contains('middleware=List<Type>.unmodifiable(middleware)'),
            reason:
                'fromTrusted still snapshots the collection it is handed: the '
                'const ctor is the opt-in, not a replacement. Since #1040 the '
                'snapshot of a VALUE archetype is unmodifiable, so the copy it '
                'hands back cannot alias — or mutate — the value either',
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

      test('a union leaf covering the inherited fields is mirrored', () async {
        // The bijection runs against `resolvedAllFields` — the leaf's fields
        // PLUS every ancestor's, keyed by name — not the leaf's own list, so
        // this is the path where acceptance can go wrong. The leaf redeclares
        // the root's `id`, and it must still count ONCE.
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
sealed class $Node {
  String get id;
}

@ZorphyValue()
final class $Leaf implements $Node {
  @override
  final String id;
  final String label;

  const $Leaf({required this.id, required this.label});
}
''',
        });
        expect(
          _tight(out),
          contains('constLeaf({requiredthis.id,requiredthis.label});'),
          reason:
              'a leaf whose const constructor covers every union field is '
              'mirrored, both formals included',
        );
      });

      test('a generic leaf mirrors with its type parameter in scope', () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Slice<T> {
  final List<T> items;

  const $Slice(this.items);
}
''',
        });
        expect(
          _tight(out),
          contains(
            'finalclassSlice<T>implementsZorphyValueBase,ZorphyBoundedWireEncodable{',
          ),
          reason: 'the generated class keeps the spec type parameter',
        );
        expect(
          _tight(out),
          contains('constSlice(this.items);'),
          reason:
              'the mirrored formals are emitted inside `Slice<T>`, so the '
              'spec type parameter is in scope without being re-declared',
        );
      });

      test('a model type reference in a default lowers to the generated '
          'type', () async {
        // The generated class is `Child`; it does not implement `$Child`, so
        // a `const <$Child>[]` default left verbatim would not type-check
        // against the `List<Child>` field it initializes.
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
sealed class $Child {
  const $Child();
}

@ZorphyValue()
final class $Parent {
  final List<$Child> children;

  const $Parent({this.children = const <$Child>[]});
}
''',
        });
        expect(
          _tight(out),
          contains('constParent({this.children=const<Child>[]});'),
          reason:
              r'the spliced default gets the same `$`-lowering every other '
              'source fragment does, so the literal names the generated type',
        );
      });

      test('a default naming another type\'s static is mirrored', () async {
        // The refusal below is narrow: only the spec class's OWN statics are
        // missing from the generated class. Another type's static resolves.
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

class Tier {
  static const pro = 'pro';
}

@ZorphyValue()
final class $Plan {
  final String id;
  final String tier;

  const $Plan({required this.id, this.tier = Tier.pro});
}
''',
        });
        expect(
          _tight(out),
          contains('constPlan({requiredthis.id,this.tier=Tier.pro});'),
          reason: '`Tier` is another type, so its static still resolves',
        );
      });

      test(
        'the emitted constructor documents the no-snapshot trade-off',
        () async {
          final (_, out) = await _compose({'nodes.dart': _routeShape});
          expect(
            out,
            contains(
              '/// a mutable collection handed here becomes this value\'s '
              'contents.',
            ),
            reason:
                'the constructor is reachable in a plain, non-`const` call, '
                'where it aliases the caller\'s collection — a caller must be '
                'able to read that off the constructor it is calling',
          );
          expect(
            out,
            contains('/// Pass an immutable collection, or use [fromTrusted],'),
            reason: 'the snapshotting entry point is named in the same comment',
          );
        },
      );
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

    test('a const constructor carrying an assert is not mirrored', () async {
      // The mirror copies the SIGNATURE only. Emitting it here would make
      // `const Money(-5)` legal on the generated class while the spec's own
      // constructor rejects it — an invariant a caller cannot see, dropped.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Money {
  final int cents;

  const $Money(this.cents) : assert(cents >= 0);
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constMoney(')),
        reason:
            'the parameter list bijects onto the fields, but the assert does '
            'not travel, so nothing is emitted',
      );
    });

    test('a const constructor with an initializer-list transform is not '
        'mirrored', () async {
      // `seats` names a field, so the count/name check alone accepts this —
      // and the transform (`seats < 0 ? 0 : seats`) is exactly what a
      // field-formal mirror cannot reproduce.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Clamped {
  final String id;
  final int seats;

  const $Clamped({required this.id, required int seats})
      : seats = seats < 0 ? 0 : seats;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constClamped(')),
        reason:
            'the mirrored constructor would store the raw argument instead of '
            'the clamped value the spec constructor stores',
      );
    });

    test('a redirecting const factory is not mirrored', () async {
      // `= $Count._` is not an initializer, so the bare-signature check passed
      // and the mirror dropped the target's assert.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Count {
  final int cents;

  const $Count._({required this.cents}) : assert(cents >= 0);
  const factory $Count({required int cents}) = $Count._;
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constCount(')),
        reason:
            'the factory redirects to a constructor whose assert does not '
            'travel, so the mirror would accept what the spec rejects',
      );
    });

    test('a default constructing another archetype is not mirrored', () async {
      // `Child` gets no mirror (its constructor carries an assert), so the
      // spliced default `const Child(1)` would name a constructor the
      // generated class does not have.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Child {
  final int cents;

  const $Child(this.cents) : assert(cents >= 0);
}

@ZorphyValue()
final class $Parent {
  final $Child child;

  const $Parent({this.child = const $Child(1)});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constParent(')),
        reason:
            'the default references an archetype constructor this emitter '
            'cannot prove was mirrored',
      );
    });

    test('a default constructing a non-archetype is still mirrored', () async {
      // The refusal is narrow: only `$`-prefixed archetype references are
      // unprovable. An ordinary const class resolves in the generated part.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Timed {
  final Duration timeout;

  const $Timed({this.timeout = const Duration(seconds: 1)});
}
''',
      });
      expect(
        _tight(out),
        contains('constTimed({this.timeout=constDuration(seconds:1)});'),
        reason: '`Duration` is not an archetype, so its constructor resolves',
      );
    });

    test('a static member of another name does not make a bare default local', () async {
      // The refusal keys on the DEFAULT's name matching a static's name. A class
      // that merely HAS statics is not refusing anything: `marker` is a
      // library-level constant the generated part can see, so it travels.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

const marker = 'm';

@ZorphyValue()
final class $Sibling {
  static const other = 'x';

  final String id;
  final String label;

  const $Sibling({required this.id, this.label = marker});
}
''',
      });
      expect(
        _tight(out),
        contains('constSibling({requiredthis.id,this.label=marker});'),
        reason:
            '`other` is static but the default names `marker`, so nothing the '
            'generated class cannot resolve is being spliced',
      );
    });

    test('a named constructor declared first does not mask the unnamed one', () async {
      // The scan has to walk past a named constructor without consulting its
      // initializer list, and still find the bare unnamed one below it. A scan
      // that stops at the first constructor it cannot use reads `fromSpec`'s
      // initializer list and concludes the class is not a bare signature.
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Shifted {
  final String id;
  final String label;

  const $Shifted.fromSpec({required this.id}) : label = 'x';
  const $Shifted({required this.id, this.label = ''});
}
''',
      });
      expect(
        _tight(out),
        contains("constShifted({requiredthis.id,this.label=''});"),
        reason:
            'the mirrored constructor is the UNNAMED one, with its own '
            'parameter list — not the named constructor above it',
      );
    });

    test('a default naming one of the class own static members is not '
        'mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Example {
  static const fallback = 'x';

  final String id;
  final String label;

  const $Example({required this.id, this.label = fallback});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constExample(')),
        reason:
            'the generated class does not re-declare `fallback`, so a spliced '
            '`this.label = fallback` would not resolve',
      );
    });

    test('a union leaf whose inherited field is a computed getter is '
        'mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
sealed class $Node {
  String get id;
}

@ZorphyValue()
final class $Leaf implements $Node {
  @override
  String get id => 'n';
  final String label;

  const $Leaf({required this.label});
}
''',
      });
      expect(
        _tight(out),
        contains('constLeaf('),
        reason:
            'since #972 the leaf`s `@override String get id => ...` is a '
            'COMPUTED getter, not payload, so the parameter list (`label`) is '
            'everything the mirror must initialize — the refusal this test was '
            'written for no longer applies to this shape',
      );
    });

    test('a self-qualified own-static default is not mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Example {
  static const fallback = 'x';

  final String id;
  final String label;

  const $Example({required this.id, this.label = $Example.fallback});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constExample(')),
        reason:
            'the spec spelling lowers to `Example.fallback`, and the generated '
            'class declares no statics either',
      );
    });

    test('an already-lowered self-qualified default is not mirrored', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Example {
  static const fallback = 'x';

  final String id;
  final String label;

  const $Example({required this.id, this.label = Example.fallback});
}
''',
      });
      expect(
        _tight(out),
        isNot(contains('constExample(')),
        reason:
            'a spec may spell the generated name directly; it does not resolve '
            'there either',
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
