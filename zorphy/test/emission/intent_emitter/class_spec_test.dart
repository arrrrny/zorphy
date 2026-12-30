// Paired test for zorphy/lib/src/emission/intent_emitter/class_spec.dart:
// the class modifiers a generated intent hierarchy carries.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../../support/flat_source.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.intent_class_spec_tmp');

Future<PolymorphicIr> _resolve(String source) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  final libraryPath = '${fixture.path}/intents.dart';
  File(libraryPath).writeAsStringSync(source);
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

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test('a sealed root, an abstract dispatch node and final leaves', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$RootIntent {
  String get id;
}

@ZorphyIntent(replaySafe: true)
abstract class \$MidIntent implements \$RootIntent {
  String get id;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent implements \$MidIntent {
  String get id;
  String get extra;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // `switch (intent)` over the root stays exhaustive...
    expect(out, contains('sealed class RootIntent'));
    // ...an unsealed intermediate is itself a possible pattern...
    expect(out, contains('abstract class MidIntent'));
    // ...and a concrete leaf is final: its ==/hashCode assume no subclass
    // (a subclass would compare equal while hashing a different runtimeType).
    expect(out, contains('final class LeafIntent'));
  });

  test('@override lands only on computed getters that override an '
      'archetype ancestor', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

abstract class Contract {
  String get label;
}

@ZorphyIntent(replaySafe: true)
abstract class \$RootIntent implements Contract {
  String get id;
  String get label => 'root-' + id;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent implements \$RootIntent {
  String get id;
  String get label => 'leaf-' + id;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // The root's computed getter answers a plain interface, not an archetype
    // ancestor: @override there would be an analyzer error.
    expect(out, contains("String get label => 'root-' + id;"));
    expect(out, isNot(contains("@override String get label => 'root-' + id;")));
    // The leaf's computed getter redeclares its archetype ancestor's getter.
    expect(out, contains("@override String get label => 'leaf-' + id;"));
  });

  test('a cross-library intent base is base with an abstract copyWith '
      'interface', () async {
    final root = _tmpRoot.absolute;
    root.createSync(recursive: true);
    final fixture = root.createTempSync('fixture_');
    try {
      File('${fixture.path}/base.dart').writeAsStringSync('''
$_annotationImport
part 'base.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$Command {}

@ZorphyIntent(replaySafe: true)
abstract class \$CommandLocal implements \$Command {
  String get localText;
}
''');
      File('${fixture.path}/other.dart').writeAsStringSync('''
import 'base.dart';
$_annotationImport

@ZorphyIntent(replaySafe: true)
abstract class \$CommandForeign implements \$Command {
  String get foreignText;
}
''');
      final collection = AnalysisContextCollection(
        includedPaths: [fixture.path],
      );
      final basePath = '${fixture.path}/base.dart';
      final otherPath = '${fixture.path}/other.dart';
      final baseLib =
          (await collection
                      .contextFor(basePath)
                      .currentSession
                      .getResolvedLibrary(basePath)
                  as ResolvedLibraryResult)
              .element;
      final otherLib =
          (await collection
                      .contextFor(otherPath)
                      .currentSession
                      .getResolvedLibrary(otherPath)
                  as ResolvedLibraryResult)
              .element;
      final ir = HierarchyResolver.resolveLibraries([baseLib, otherLib]);
      await collection.dispose();
      final basePrefix = '${baseLib.uri}#';
      final localNames = {
        for (final node in ir.nodes.values)
          if (node.qualifiedName.startsWith(basePrefix)) node.qualifiedName,
      };
      final out = flatSource(
        const ArchetypeComposer().compose(
          ir,
          classIr: ir,
          onlyNodeQualNames: localNames,
        ),
      );

      // A sealed/final type cannot be implemented outside its library, so a
      // base with a cross-library intent leaf must be `base` and carry the
      // abstract copyWith contract its cross-library child implements.
      expect(out, contains('abstract base class Command'));
      expect(out, contains('CommandCopyWith get copyWith;'));
      // The base's interface is emitted without a concrete carrier impl: an
      // abstract intent cannot be constructed.
      expect(out, isNot(contains('class _CommandCopyWith')));
      expect(out, contains('implements CommandCopyWith'));
      // The foreign leaf is still withheld from the local part.
      expect(out, isNot(contains('CommandForeign')));
      expect(out, isNot(contains('foreignText')));
    } finally {
      if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    }
  });
}
