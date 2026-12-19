// Regression test for arrrrny/zorphy#1152: a field declared `Object?` is
// written through an `as Object?` cast on several emission paths. A cast to a
// top type can never narrow, and `dart analyze --fatal-infos` reports it as
// `unnecessary_cast` on the generated part (the Vendure compiles-clean gate).
//
// The IR is resolved from real Dart source through the analyzer, so the
// assertions cover every emitter the composer runs for the fixture: the
// descriptor write bridge, the JSON-pointer lens setter (visible and
// subtype-only), `decodeKey`, the copyWith carriers (entity and intent).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../support/probe_analysis_options.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// One library carrying every shape that emits a cast of a widened value back
/// to a field's declared type:
///
/// - `$Widget.payload` — a plain `Object?` field (descriptor write bridge,
///   visible lens setter, copyWith carrier);
/// - `$Child.extra` — a subtype-only `Object?` field (subtype lens write);
/// - `$Box.payload` — an `Object?` PRINCIPAL KEY (decodeKey);
/// - `$InspectIntent.payload` — an intent field (intent copyWith carrier).
const _allShapes =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Widget {
  String get id;
  Object? get payload;
}

@ZorphyValue()
abstract class \$Base {
  String get id;
}

@ZorphyValue()
abstract class \$Child extends \$Base {
  Object? get extra;
}

@ZorphyEntity(principalKey: #payload)
abstract class \$Box {
  Object? get payload;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectIntent {
  Object? get payload;
}
''';

/// A plain entity with a widened `Object?` field (#1152) and a non-nullable
/// `Object` field (#1160), plus an intent with a non-nullable `Object` field
/// (#1160 on the intent carrier): the exact shapes the issues report, used for
/// the end-to-end `--fatal-infos` probe. The broader [_allShapes] fixture stays
/// text-only because a nullable PRINCIPAL KEY also surfaces diagnostics
/// unrelated to these casts (the descriptor interface returns the key as
/// `Object`, and its `is! Object` guard is always false).
const _objectField =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Widget {
  String get id;
  Object? get payload;
  Object get nonNullablePayload;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectIntent {
  Object get data;
  String get sku;
}
''';

/// Writes [sources] into a fresh temp directory, resolves the library at
/// [libraryName] and hands its classes to [HierarchyResolver.resolveLibrary].
///
/// The fixture lives in-package so `package:zorphy_annotation` resolves, but
/// it is removed on every path — including a failed analysis.
Future<PolymorphicIr> _resolve(
  Map<String, String> sources, {
  String libraryName = 'nodes.dart',
}) async {
  final root = Directory('test/.issue1152_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  try {
    for (final entry in sources.entries) {
      File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
    }
    final libraryPath = '${fixture.path}/$libraryName';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final resolved =
          await collection
                  .contextFor(libraryPath)
                  .currentSession
                  .getResolvedLibrary(libraryPath)
              as ResolvedLibraryResult;
      return HierarchyResolver.resolveLibrary(resolved.element);
    } finally {
      await collection.dispose();
    }
  } finally {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  }
}

void main() {
  tearDownAll(() {
    final root = Directory('test/.issue1152_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('Object? field casts (#1152)', () {
    test(
      'a widened Object? field is never written through `as Object?`',
      () async {
        final ir = await _resolve({'nodes.dart': _allShapes});
        final out = const ArchetypeComposer().compose(ir);
        expect(out, isNot(contains('as Object?')));
      },
    );

    test('the emitted Object? part analyzes clean under --fatal-infos', () async {
      final ir = await _resolve({'nodes.dart': _objectField});
      final out = const ArchetypeComposer().compose(ir);
      final probe = Directory('test/.issue1152_tmp').absolute.path;
      Directory(probe).createSync(recursive: true);
      final fixture = Directory(probe).createTempSync('fixture_');
      addTearDown(() {
        final rootDir = fixture.parent;
        if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
      });
      File('${fixture.path}/pubspec.yaml').writeAsStringSync(
        'name: probe_object_field_1152\n'
        'environment:\n'
        '  sdk: ">=3.11.0 <4.0.0"\n'
        'dependencies:\n'
        '  zorphy_annotation:\n'
        '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
      );
      writeProbeAnalysisOptions(fixture.path);
      Directory('${fixture.path}/lib').createSync();
      File('${fixture.path}/lib/emitted.dart').writeAsStringSync(
        "import 'package:zorphy_annotation/zorphy_annotation.dart';\n\n$out",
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
