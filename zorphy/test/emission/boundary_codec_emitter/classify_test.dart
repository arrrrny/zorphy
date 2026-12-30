// Issue #1440 — criterion 5: a Record/Function field type has no canonical
// JSON form, so the boundary codec must REFUSE it with a clear diagnostic
// instead of emitting `jsonEncode` code that crashes at run time.
//
// The refusal lives in the boundary classifier (`_shapeOfType` in
// classify.dart): a Record or Function field/element type throws instead of
// falling through to `_Shape.scalar`.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

final _tmpRoot = Directory('test/.boundary_record_tmp');

Matcher get _refusesWithClearDiagnostic => throwsA(
  predicate(
    (e) => e is StateError && e.message.contains('Record or Function type'),
  ),
);

Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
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
}

void main() {
  tearDownAll(() {
    if (_tmpRoot.existsSync()) _tmpRoot.deleteSync(recursive: true);
  });

  test(
    'a Record field is refused with a clear diagnostic (not a crash)',
    () async {
      final ir = await _resolve({
        'intents.dart':
            '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$RecordIntent {
  (int, String) get pair;
}
''',
      });
      expect(
        () => const ArchetypeComposer().compose(ir),
        _refusesWithClearDiagnostic,
      );
    },
  );

  test('a Function-typed field is refused with the same diagnostic', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$FnIntent {
  void Function(int) get cb;
}
''',
    });
    expect(
      () => const ArchetypeComposer().compose(ir),
      _refusesWithClearDiagnostic,
    );
  });

  test('a Function returning a parenthesized Record is refused '
      '(review gap: parenthesized return slips to scalar)', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ParenReturnFnIntent {
  ({int a}) Function() get cb;
}
''',
    });
    expect(
      () => const ArchetypeComposer().compose(ir),
      _refusesWithClearDiagnostic,
    );
  });

  test('a Function returning a parenthesized generic is refused '
      '(review gap: parenthesized return slips to scalar)', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ParenGenericReturnFnIntent {
  (Map<String, int>) Function() get cb;
}
''',
    });
    expect(
      () => const ArchetypeComposer().compose(ir),
      _refusesWithClearDiagnostic,
    );
  });

  test('a Record nested as a collection element is refused too', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ListRecordIntent {
  List<(int, String)> get pairs;
}
''',
    });
    expect(
      () => const ArchetypeComposer().compose(ir),
      _refusesWithClearDiagnostic,
    );
  });

  test('a Record nested as a map value is refused too', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$MapRecordIntent {
  Map<String, (int, String)> get byPair;
}
''',
    });
    expect(
      () => const ArchetypeComposer().compose(ir),
      _refusesWithClearDiagnostic,
    );
  });

  test('a plain scalar field still composes (no false positive)', () async {
    final ir = await _resolve({
      'intents.dart':
          '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$PlainIntent {
  String get name;
  int get count;
  List<String> get tags;
}
''',
    });
    expect(() => const ArchetypeComposer().compose(ir), returnsNormally);
  });
}
