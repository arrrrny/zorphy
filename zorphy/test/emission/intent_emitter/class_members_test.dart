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

  test('an overriding toWire keeps the inherited encoder name', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$RootIntent<T> {
  T get value;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent<U> implements \$RootIntent<U> {
  U get value;
  String get label;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // Dart requires an overriding method's named parameters to keep the
    // overridden declaration's names. `LeafIntent<U> implements
    // RootIntent<U>`, so the leaf's encoder parameter is named after the
    // ROOT's `T`, while its type keeps the leaf's own `U`.
    expect(
      out,
      contains(
        'Map<String, Object?> Function(U value, {int depth, int maxDepth})? '
        'encodeT',
      ),
      reason: 'the override must keep the inherited parameter name',
    );
    expect(out, isNot(contains('encodeU')));
    expect(out, contains('final encoder = encodeT;'));
  });

  test('a collection payload field is snapshotted, never aliased '
      '(#1280)', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false, name: 'ScrapePage')
abstract class \$ScrapePageIntent {
  Map<String, Object?> get target;
  String get refreshKey;
  Map<String, String> get requestSlots;
  List<String>? get tags;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // The constructor copies every declared collection into an unmodifiable
    // one, exactly as @ZorphyValue's fromTrusted does: a caller keeping the
    // map it passed must not be able to re-key an already-built intent.
    expect(
      out,
      contains('target = Map<String, Object?>.unmodifiable(target)'),
      reason: 'a non-nullable map is snapshotted',
    );
    expect(
      out,
      contains('requestSlots = Map<String, String>.unmodifiable(requestSlots)'),
    );
    expect(
      out,
      contains('tags = tags == null ? null : List<String>.unmodifiable(tags)'),
      reason: 'an explicit null stays null; a list is copied',
    );
    // The field formal is what aliases the caller's collection; it must be
    // gone for a collection field and kept for a scalar one.
    expect(out, isNot(contains('required this.target')));
    expect(out, contains('required this.refreshKey'));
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

    // A nullable field clears on explicit null; #1387/#1451 widen a concrete
    // nullable field to `Object? = _sentinel` in the public copyWith interface
    // (matching the carrier). A plain dynamic field admits null without a
    // source `?` (#433) and must NOT widen to `dynamic?`.
    expect(
      out,
      contains('call({String? sku, Object? note = _sentinel, dynamic extra})'),
    );
    expect(out, contains('Object? note = _sentinel'));
    expect(out, contains('Object? extra = _sentinel'));
    expect(out, contains('note: _zorphyCopyWithIdentical(note, _sentinel)'));
  });

  /// The `{...}` body of the emitted `intentDigest()` map.
  String digestMap(String out) {
    final match = RegExp(
      r'intentDigest\(\) => ZorphyIntentDigest\.compute\(intentName, \{(.*?)\}\);',
    ).firstMatch(out);
    expect(match, isNotNull, reason: 'no intentDigest() in:\n$out');
    return match!.group(1)!;
  }

  test('the digest map is narrowed by the declared identity', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$ScopedIntent {
  String get target;
  String get requestSlots;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    expect(digestMap(out), contains("'target':"));
    expect(digestMap(out), isNot(contains("'requestSlots':")));
    expect(
      out,
      contains("'requestSlots':"),
      reason: 'the wire payload keeps every field',
    );
  });

  test(
    'an excluded field leaves the digest without an identity list',
    () async {
      final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ExcludedIntent {
  String get target;
  @ZorphyField(includeInDigest: false)
  String get requestSlots;
}
''');

      final out = flatSource(IntentEmitter().emitIntents(ir));

      expect(digestMap(out), contains("'target':"));
      expect(digestMap(out), isNot(contains("'requestSlots':")));
      expect(out, contains("'requestSlots':"));
    },
  );
}
