// Regression tests for issue #1018: the spec's declared constructor defaults
// must reach the generated constructors.
//
// #823/#826 mirrored a spec's `const` unnamed constructor, defaults included,
// but the snapshotting `fromTrusted` seam still made every non-nullable field
// `required` and the boundary codec still treated an omitted key as a
// violation. A config archetype
//
//   const $ClientConfig({
//     this.timeout = const Duration(seconds: 30),
//     this.maxRedirects = 5,
//     this.headers = const <String, String>{},
//   });
//
// therefore could not be built with zero boilerplate through the trusted seam
// (`ClientConfig.fromTrusted()`), and a wire payload omitting a defaulted key
// was rejected instead of falling back to the declared value.
//
// The contract these tests pin (issue #1018):
//  * `fromTrusted` carries the declared default for every field that has one,
//    and stays `required` only where no default exists and the field is
//    non-nullable;
//  * a collection default is carried AND the collection is still snapshotted;
//  * `fromWire` applies the declared default when a key is absent, and still
//    records a violation for a key present with the wrong shape;
//  * a default the generated class cannot resolve (the spec's own static, a
//    member of another archetype) is NOT carried — the field stays required,
//    exactly as the #823 mirror refuses it;
//  * the generated code compiles and runs under `dart analyze --fatal-infos`.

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
  final root = Directory('test/.issue1018_tmp').absolute.path;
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
  final probe = Directory('test/.issue1018_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_1018\n'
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

/// The issue's own example shape: a value whose fields are all defaulted,
/// including a collection, behind a spec `const` constructor.
const _configShape =
    '$_annotationImport'
    r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $ClientConfig {
  final Duration timeout;
  final int maxRedirects;
  final Map<String, String> headers;

  const $ClientConfig({
    this.timeout = const Duration(seconds: 30),
    this.maxRedirects = 5,
    this.headers = const <String, String>{},
  });
}
''';

void main() {
  group('#1018 fromTrusted carries the declared defaults', () {
    test('scalar and collection defaults land on the trusted seam', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      final tight = _tight(out);
      expect(
        tight,
        contains(
          'ClientConfig.fromTrusted({'
          'this.timeout=constDuration(seconds:30),'
          'this.maxRedirects=5,'
          'Map<String,String>headers=const<String,String>{}})',
        ),
        reason:
            'a defaulted field is optional on fromTrusted; only a field with '
            'neither a default nor nullability stays required',
      );
    });

    test('a defaulted collection is still snapshotted', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      expect(
        _tight(out),
        contains('headers=Map<String,String>.unmodifiable(headers)'),
        reason:
            'carrying the default must not turn the trusted seam into an '
            'aliasing constructor — and since #1040 the snapshot of a VALUE '
            'archetype is unmodifiable, not a mutable copy',
      );
    });

    test('the spec const mirror and the trusted seam coexist', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      final tight = _tight(out);
      expect(
        tight,
        contains(
          'constClientConfig({'
          'this.timeout=constDuration(seconds:30),'
          'this.maxRedirects=5,'
          'this.headers=const<String,String>{}});',
        ),
        reason: 'the #823 mirror is unchanged',
      );
      expect(
        tight,
        contains('ClientConfig.fromTrusted('),
        reason: 'the trusted seam is still emitted beside it',
      );
    });
  });

  group('#1018 fromWire falls back to the declared default', () {
    test('an omitted key decodes to the declared default', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      final tight = _tight(out);
      expect(
        tight,
        contains(
          'timeout:rawMap.containsKey(\'timeout\')?_timeout!'
          ':_zorphyDefault_timeout()',
        ),
        reason: 'a missing scalar key resolves to the declared default',
      );
      expect(
        tight,
        contains(
          'maxRedirects:rawMap.containsKey(\'maxRedirects\')?_maxRedirects!'
          ':_zorphyDefault_maxRedirects()',
        ),
        reason: 'the fallback is per field, not a class-wide policy',
      );
      expect(
        tight,
        contains(
          'headers:rawMap.containsKey(\'headers\')?_headers!'
          ':_zorphyDefault_headers()',
        ),
        reason: 'a missing collection key resolves to the declared default',
      );
      // The default is evaluated by a zero-argument static, outside the
      // decoder's own parameter scope: `depth`/`mode`/`i` and the per-field
      // locals there can shadow a library-level name the default references.
      expect(
        tight,
        contains(
          'staticDuration_zorphyDefault_timeout()'
          '{returnconstDuration(seconds:30);}',
        ),
        reason: 'each carried default gets its own collision-free binding',
      );
    });

    test('a present but corrupt key is still a violation', () async {
      final (_, out) = await _compose({'nodes.dart': _configShape});
      // The decode guard keys on the KEY being present, so a present null on a
      // non-nullable defaulted field still runs the decoder and records its
      // FieldViolation; only an absent key skips it.
      expect(
        _tight(out),
        contains('if(rawMap.containsKey(\'timeout\')){'),
        reason:
            'the default is a fallback for absence, not a swallower of '
            'type violations',
      );
    });
  });

  group('#1018 an unresolvable default is not carried', () {
    test(
      'a default naming the spec own static keeps the field required',
      () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Guarded {
  static const fallback = 9;

  final int count;

  const $Guarded({this.count = fallback});
}
''',
        });
        expect(
          _tight(out),
          contains('Guarded.fromTrusted({requiredthis.count})'),
          reason:
              'the generated class does not re-declare the spec statics, so '
              'the spliced default would not resolve',
        );
      },
    );

    test(
      'a default constructing another archetype keeps the field required',
      () async {
        final (_, out) = await _compose({
          'nodes.dart':
              '$_annotationImport'
              r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Tier {
  static const pro = 'pro';

  final String name;

  const $Tier({required this.name});
}

@ZorphyValue()
final class $Plan {
  final $Tier tier;

  const $Plan({this.tier = const $Tier(name: 'x')});
}
''',
        });
        expect(
          _tight(out),
          contains('Plan.fromTrusted({requiredthis.tier})'),
          reason:
              r'whether `$Tier` has a mirrored constructor is a decision for '
              'that class, so this one cannot assume it',
        );
      },
    );

    test('a model type in a default lowers to the generated type', () async {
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
        contains('Parent.fromTrusted({List<Child>children=const<Child>[]})'),
        reason: r'the generated class is `Child`, never `$Child`',
      );
    });
  });

  group('#1018 an explicit null stays distinct from an absent key', () {
    const probeShape =
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Probe {
  final String? note;
  final int count;

  const $Probe({this.note = 'fallback', this.count = 7});
}
''';

    test('the fallback is keyed on presence, and a null round-trips', () async {
      final (_, out) = await _compose({'nodes.dart': probeShape});
      final tight = _tight(out);
      expect(
        tight,
        contains(
          'note:rawMap.containsKey(\'note\')?_note:_zorphyDefault_note()',
        ),
        reason: 'a present null is the field value; only absence defaults',
      );
      expect(
        tight,
        contains(
          'count:rawMap.containsKey(\'count\')?_count!'
          ':_zorphyDefault_count()',
        ),
      );
      expect(
        tight,
        contains('map[\'note\']=_note==null?null:_note;'),
        reason:
            'a nullable defaulted field writes its null, or null would decode '
            'back as the default',
      );
    });

    test('present null and absent key decode differently at runtime', () async {
      final (_, body) = await _compose({'nodes.dart': probeShape});
      final fixture = _probe({
        'emitted.dart': "$_annotationImport\n$body",
        'caller.dart':
            "import 'emitted.dart';\n"
            'void main() {\n'
            '  final absent = Probe.fromWire(<String, Object?>{\'count\': 1});\n'
            '  if (!absent.isOk || absent.getOrThrow().note != \'fallback\') {\n'
            "    throw StateError('an absent nullable key must take the default');\n"
            '  }\n'
            '  final present = Probe.fromWire('
            '<String, Object?>{\'note\': null, \'count\': 1});\n'
            '  if (!present.isOk || present.getOrThrow().note != null) {\n'
            "    throw StateError('an explicit null must stay null');\n"
            '  }\n'
            '  final encoded = present.getOrThrow().toWire();\n'
            '  if (!encoded.containsKey(\'note\') || encoded[\'note\'] != null) {\n'
            "    throw StateError('a null must round-trip as a present null');\n"
            '  }\n'
            '  final bad = Probe.fromWire('
            '<String, Object?>{\'note\': null, \'count\': null});\n'
            '  if (bad.isOk) {\n'
            "    throw StateError('a present null is a violation for int');\n"
            '  }\n'
            '}\n',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
      final run = Process.runSync('dart', [
        'run',
        'lib/caller.dart',
      ], workingDirectory: fixture.path);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));
  });

  group('#1018 a default is evaluated where the spec wrote it', () {
    test('a decoder parameter cannot capture a library constant', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

const int depth = 5;

@ZorphyValue()
final class $Shadowed {
  final int count;

  const $Shadowed({this.count = depth});
}
''',
      });
      expect(
        _tight(out),
        contains('staticint_zorphyDefault_count(){returndepth;}'),
        reason: 'the default runs in a scope with no decoder parameters',
      );
      final fixture = _probe({
        'emitted.dart': '$_annotationImport\nconst int depth = 5;\n$out',
        'caller.dart':
            "import 'emitted.dart';\n"
            'void main() {\n'
            '  final value = Shadowed.fromWire(<String, Object?>{});\n'
            '  if (!value.isOk || value.getOrThrow().count != 5) {\n'
            "    throw StateError('the decoder parameter shadowed depth');\n"
            '  }\n'
            '}\n',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
      final run = Process.runSync('dart', [
        'run',
        'lib/caller.dart',
      ], workingDirectory: fixture.path);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));

    test('an archetype-looking default inside a string is kept', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Labeled {
  final String label;

  const $Labeled({this.label = r'$Tier.'});
}
''',
      });
      expect(
        _tight(out),
        contains(r"Labeled.fromTrusted({this.label=r'$Tier.'})"),
        reason: r'the `$Tier.` sits inside a raw string, not a reference',
      );
    });

    test('a compound default naming an own static is refused', () async {
      final (_, out) = await _compose({
        'nodes.dart':
            '$_annotationImport'
            r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class $Compound {
  static const fallback = 9;

  final int count;

  const $Compound({this.count = fallback + 1});
}
''',
      });
      expect(
        _tight(out),
        contains('Compound.fromTrusted({requiredthis.count})'),
        reason:
            'the generated class does not re-declare `fallback`, so the '
            'compound default would not resolve',
      );
    });
  });

  group('#1018 the generated constructors are usable', () {
    test('default constructors compile and run under --fatal-infos', () async {
      final (_, body) = await _compose({'nodes.dart': _configShape});
      final fixture = _probe({
        'emitted.dart': "$_annotationImport\n$body",
        'caller.dart':
            "import 'emitted.dart';\n"
            // The issue's acceptance: `ClientConfig()` with no boilerplate.
            'const ClientConfig configured = ClientConfig();\n'
            'ClientConfig trusted() => ClientConfig.fromTrusted();\n'
            'void main() {\n'
            '  if (configured.timeout.inSeconds != 30) {\n'
            "    throw StateError('const default lost');\n"
            '  }\n'
            '  if (configured.maxRedirects != 5) {\n'
            "    throw StateError('scalar default lost');\n"
            '  }\n'
            '  if (configured.headers.isNotEmpty) {\n'
            "    throw StateError('collection default lost');\n"
            '  }\n'
            '  final fromTrusted = trusted();\n'
            '  if (fromTrusted.timeout.inSeconds != 30 ||\n'
            '      fromTrusted.maxRedirects != 5 ||\n'
            '      fromTrusted.headers.isNotEmpty) {\n'
            "    throw StateError('fromTrusted default lost');\n"
            '  }\n'
            '  final decoded = ClientConfig.fromWire(<String, Object?>{});\n'
            '  if (!decoded.isOk) {\n'
            "    throw StateError('every key is defaulted, so {} decodes');\n"
            '  }\n'
            '  final value = decoded.getOrThrow();\n'
            '  if (value.timeout.inSeconds != 30 || value.maxRedirects != 5 ||\n'
            '      value.headers.isNotEmpty) {\n'
            "    throw StateError('wire default lost');\n"
            '  }\n'
            '}\n',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
      final run = Process.runSync('dart', [
        'run',
        'lib/caller.dart',
      ], workingDirectory: fixture.path);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));
  });
}
