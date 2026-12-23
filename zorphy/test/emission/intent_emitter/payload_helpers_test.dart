// Paired test for zorphy/lib/src/emission/intent_emitter/payload_helpers.dart:
// the toWire payload entries (caller-encoder forwarding) and the digest field
// map.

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

final _tmpRoot = Directory('test/.intent_payload_helpers_tmp');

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

  test('every generic field shape forwards the caller encoder', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> {
  T get value;
  List<T> get items;
  Set<T> get tags;
  Map<String, T> get byKey;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // The bare field, the List element, the Set element and the Map value all
    // read the SAME caller encoder instead of only the runtime fallback. The
    // patterns tolerate the formatter's line breaks.
    for (final shape in [
      RegExp(r'this\.items\s*\.map\(\s*\(e\) =>'),
      RegExp(r'this\.tags\s*\.map\(\s*\(e\) =>'),
      RegExp(r'this\.byKey\s*\.map\(\s*\(key, e\) => MapEntry\(\s*key,'),
    ]) {
      expect(out, contains(shape), reason: 'the collection shape $shape maps');
    }
    expect(
      RegExp(r'final encoder = encodeT;').allMatches(out).length,
      4,
      reason: 'one encoder read per generic field shape',
    );
    expect(out, isNot(contains('encodeU')));
  });

  test('the runtime fallback advances depth inside collections', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> {
  T get value;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // A self-referencing collection under an unencoded `T` must trip the same
    // depth guard the archetype path throws instead of recursing unbounded.
    expect(out, contains('Object? encode(Object? e, int depth)'));
    expect(out, contains('if (depth > maxDepth)'));
    expect(out, contains("max_depth_exceeded"));
    expect(out, contains('e.map((e) => encode(e, depth + 1))'));
    expect(out, contains('encode(v, depth)'));
  });

  test('the digest field map is encoder-independent', () async {
    final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$BoxIntent<T> {
  T get value;
  String get label;
}
''');

    final out = flatSource(IntentEmitter().emitIntents(ir));

    // `intentDigest()` takes no arguments: it hashes the raw field, never a
    // caller encoder, so its map must not name `encodeT`.
    final digest = _digestSection(out);
    expect(digest, contains("'label': this.label"));
    expect(digest, contains("'value': this.value"));
    expect(digest, isNot(contains('encodeT')));
  });

  // Issue #1273: the digest is the intent's durable IDENTITY, so a field that
  // must survive crash recovery on the wire may still be excluded from it.
  group('#1273 — digest scoping keeps the wire complete', () {
    test(
      'includeInDigest: false drops the field from the digest only',
      () async {
        final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$ScrapeIntent {
  String get target;
  @ZorphyField(includeInDigest: false)
  List<String> get requestSlots;
}
''');

        final out = flatSource(IntentEmitter().emitIntents(ir));
        final wire = _toWireSection(out);
        final digest = _digestSection(out);

        expect(wire, contains("'requestSlots':"));
        expect(wire, contains("'target':"));
        expect(digest, contains("'target': this.target"));
        expect(
          digest,
          isNot(contains("'requestSlots':")),
          reason: 'an excluded field must not enter the identity digest',
        );
      },
    );

    test('identity narrows the digest to the listed fields', () async {
      final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target, #refreshKey])
abstract class \$ScrapeIntent {
  String get target;
  String get refreshKey;
  List<String> get requestSlots;
}
''');

      final out = flatSource(IntentEmitter().emitIntents(ir));
      final wire = _toWireSection(out);
      final digest = _digestSection(out);

      expect(wire, contains("'requestSlots':"));
      expect(digest, contains("'target': this.target"));
      expect(digest, contains("'refreshKey': this.refreshKey"));
      expect(
        digest,
        isNot(contains("'requestSlots':")),
        reason: 'identity is an allowlist over the payload',
      );
    });
  });
}

/// The emitted `toWire` body, from its signature to `intentDigest`.
String _toWireSection(String out) =>
    out.substring(out.indexOf('toWire('), out.indexOf('String intentDigest()'));

/// The emitted `intentDigest` body, from its signature through the compute call.
String _digestSection(String out) => out.substring(
  out.indexOf('String intentDigest()'),
  out.indexOf('}', out.indexOf('ZorphyIntentDigest.compute')),
);
