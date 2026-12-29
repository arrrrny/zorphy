// Shared fixture helper for the composer-level #1461 tests: real Dart source
// resolved through the analyzer and composed by the same
// HierarchyResolver → ArchetypeComposer pipeline the generator uses, with an
// optional plugin registry and the owning library's provided import URIs.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';

/// Compiles [source] as a fixture library under the zorro package's test tree
/// (so `package:zorphy_annotation` resolves), then composes it with [registry]
/// (or the plain composer when null) and the given [providedImportUris].
///
/// Returns the composed source; the temporary fixture directory is removed
/// afterwards.
Future<String> composeFixture(
  String source, {
  PluginRegistry? registry,
  Set<String>? providedImportUris,
}) async {
  final root = Directory('test/.plugin_fixtures_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  final cleanup = () {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  };
  addTearDown(cleanup);
  try {
    File('${fixture.path}/nodes.dart').writeAsStringSync(source);
    final path = '${fixture.path}/nodes.dart';
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    final ir = HierarchyResolver.resolveLibrary(resolved.element);
    final composer = registry == null
        ? const ArchetypeComposer()
        : ArchetypeComposer(registry: registry);
    final out = composer.compose(ir, providedImportUris: providedImportUris);
    await collection.dispose();
    return out;
  } finally {
    cleanup();
  }
}

/// A fixture with one entity (class + patch + descriptor) and one union
/// (root + variants), exercising every composer surface a plugin hooks.
const String fixtureSource = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
class \$Product {
  \$Product({required this.id, required this.name});
  String id;
  String name;
}

@ZorphyUnion()
abstract class \$Status {
  factory \$Status.loading() = \$Loading;
  factory \$Status.done() = \$Done;
}

class \$Loading implements \$Status {
  const \$Loading();
}

class \$Done implements \$Status {
  const \$Done();
}
''';
