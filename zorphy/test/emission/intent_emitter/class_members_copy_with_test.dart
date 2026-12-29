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
import 'package:analyzer/dart/element/element.dart';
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
  String? get label;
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

/// Resolves every library in [sources] as one graph (a cross-library
/// hierarchy).
Future<PolymorphicIr> _resolveAll(Map<String, String> sources) async {
  final root = Directory('test/.intent_copy_with_tmp').absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  try {
    for (final entry in sources.entries) {
      File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
    }
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    try {
      final libraries = <LibraryElement>[];
      for (final name in sources.keys) {
        final path = '${fixture.path}/$name';
        final resolved =
            await collection
                    .contextFor(path)
                    .currentSession
                    .getResolvedLibrary(path)
                as ResolvedLibraryResult;
        libraries.add(resolved.element);
      }
      return HierarchyResolver.resolveLibraries(libraries);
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
      // The public interface widens a concrete nullable field to
      // `Object? = _sentinel` (matching the carrier).
      expect(source, contains('Object? label = _sentinel'));
    },
  );

  test('a cross-library child keeps a valid Object? override of an '
      'ancestor-widened field', () async {
    final ir = await _resolveAll({
      'base.dart':
          '''
$_annotationImport
@ZorphyIntent(replaySafe: true)
abstract class \$BaseIntent {
  String? get label;
}
''',
      'child.dart':
          '''
import 'base.dart';
$_annotationImport
part 'child.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ChildIntent implements \$BaseIntent {
  String get label;
}
''',
    });
    final source = flatSource(IntentEmitter().emitIntents(ir));

    // The child interface implements the ancestor's copyWith interface, whose
    // `label` parameter is `Object?`; redeclaring `label` non-nullable must
    // still emit `Object?` (no default) or the override fails to compile.
    expect(
      source,
      contains('implements BaseIntentCopyWith'),
      reason: 'the child interface must implement the ancestor interface',
    );
    // The non-nullable child emits `Object?` with no sentinel default.
    expect(source, contains('ChildIntent call({Object? label});'));
  });

  test(
    'a generic nullable type-parameter field is not widened to Object?',
    () async {
      final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> {
  List<T>? get label;
}
''');
      final source = flatSource(IntentEmitter().emitIntents(ir));

      // A nullable field whose type references a type parameter keeps its
      // declared generic type in the public interface; widening it to
      // `Object? = _sentinel` while a generic child stays `List<T>?` is an
      // `invalid_override`. The carrier keeps its sentinel parameter.
      expect(source, contains('BoxIntent<T> call({List<T>? label});'));
      expect(source, contains('call({Object? label = _sentinel})'));
    },
  );

  test(
    'a generic cross-library child keeps its declared List<T>? parameter',
    () async {
      final ir = await _resolveAll({
        'base.dart':
            '''
$_annotationImport
@ZorphyIntent(replaySafe: true)
abstract class \$BaseIntent<T> {
  List<T>? get label;
}
''',
        'child.dart':
            '''
import 'base.dart';
$_annotationImport
part 'child.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ChildIntent<T> implements \$BaseIntent<T> {
  List<T> get label;
}
''',
      });
      final source = flatSource(IntentEmitter().emitIntents(ir));

      expect(source, contains('implements BaseIntentCopyWith<T>'));
      expect(source, contains('ChildIntent<T> call({List<T>? label});'));
      expect(source, isNot(contains('Object? label = _sentinel')));
    },
  );
}
