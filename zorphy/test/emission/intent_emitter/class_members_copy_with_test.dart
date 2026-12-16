// Paired test for zorphy/lib/src/emission/intent_emitter/class_members_copy_with.dart:
// the copyWith carrier's per-field argument.
//
// The carrier widens every parameter to `Object?` and rebuilds through the
// private value, so the argument is the one place a field's declared type is
// re-applied: a nullable field keeps the sentinel clear-to-null and needs no
// cast to a top type (`Object?`), while a narrower field still casts.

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

/// A nullable `Object?` field (widened: no cast may narrow it), a
/// non-nullable `Object` field (the `== null` check promotes it: no cast may
/// narrow it either, #1160) and a non-nullable `String` field (the cast is
/// what re-applies the type).
const _intent =
    '$_annotationImport'
    '''
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$InspectIntent {
  Object? get payload;
  Object get data;
  String get sku;
}
''';

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.intent_copy_with_tmp').absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  try {
    File('${fixture.path}/intents.dart').writeAsStringSync(source);
    final libraryPath = '${fixture.path}/intents.dart';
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
    final root = Directory('test/.intent_copy_with_tmp');
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  test(
    'the carrier drops a cast that cannot narrow and keeps one that can',
    () async {
      final ir = await _resolve(_intent);
      final source = flatSource(IntentEmitter().emitIntents(ir));

      expect(
        source,
        isNot(contains('as Object?')),
        reason:
            'a cast to a top type is unnecessary_cast on the generated part',
      );
      expect(
        source,
        contains('? _value.payload : payload,'),
        reason: 'the sentinel still clears a nullable field to null',
      );
      expect(
        source,
        contains('data: data == null ? _value.data : data'),
        reason:
            'the == null check promoted data to Object: the cast cannot narrow',
      );
      expect(source, isNot(contains('data as Object')));
      expect(
        source,
        contains(': sku as String'),
        reason: 'a narrower declared type is still re-applied',
      );
    },
  );
}
