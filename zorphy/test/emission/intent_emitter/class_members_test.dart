// Paired test for zorphy/lib/src/emission/intent_emitter/class_members.dart:
// the intent value surface members (equality, hashing, the copyWith carrier).

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../../support/flat_source.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.intent_class_members_tmp');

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

  test('equality routes identity through the shadow-proof helper', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$WeirdIntent {
  String get identical;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // A bare `identical(this, other)` would resolve to the payload field and
    // call a String as a function.
    expect(
      out,
      contains('if (_zorphyIntentIdentical(this, other)) return true;'),
    );
    expect(out, contains('return other is WeirdIntent && '));
  });

  test('the carrier sentinel is per field shape', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$LooseIntent {
  String get sku;
  String? note;
  dynamic extra;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // A nullable field clears on explicit null; a plain dynamic one admits
    // null without a source `?` (#433) and must NOT widen to `dynamic?`.
    expect(out, contains('call({String? sku, String? note, dynamic extra})'));
    expect(out, contains('Object? note = _sentinel'));
    expect(out, contains('Object? extra = _sentinel'));
    expect(out, contains('note: _zorphyCopyWithIdentical(note, _sentinel)'));
  });
}
