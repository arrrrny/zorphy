// Paired test for zorphy/lib/src/emission/intent_emitter/decode.dart:
// the dispatch body of a generic leaf that carries a descriptor must not
// declare an unreferenced `boundT` helper (#1400).
//
// `_dispatchDecodeBody` routes a generic leaf through the leaf's own
// `descriptorFor`, which binds the plain decoders inline (`decodeT: (wire) =>
// decodeT(wire) as T`). The emitter used to also declare a `boundT` boundary
// helper on that path and never reference it, so the generated part carried an
// `unused_element` and failed `dart analyze --fatal-infos` — the red that
// blocked PR #1391's merge once the `.zorphy.dart` exclusion was removed.
// The helper is still emitted, and still used, by the static-fromWire branch
// for a leaf with no descriptor.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:code_builder/code_builder.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emission/intent_emitter.dart';
import 'package:zorphy/src/emission/polymorphic_class_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../../support/flat_source.dart';

import 'package:zorphy/src/emission/emission_name_helpers.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// A sealed root with scalar payload (so every boundary helper and the
/// sentinel pair the composition emits is referenced — no helper noise) and one
/// generic leaf that carries a descriptor, so the root's dispatch body routes
/// it through `descriptorFor` — the branch that used to declare an unreferenced
/// `boundT`. `keyed` is a non-string-key map, which is what pulls in the
/// entries helper, and `lang` is a wire-codec enum (`fromWire` + `toWire`),
/// which is what pulls in `_boundaryEnumFromWire` (#1719).
const _richHierarchy =
    '''
$_annotationImport
part 'intents.zorphy.dart';

enum WireKw {
  as\$('as'),
  ok('ok');

  const WireKw(this.wire);
  final String wire;

  static WireKw fromWire(String wire) => switch (wire) {
        'as' => WireKw.as\$,
        'ok' => WireKw.ok,
        _ => throw ArgumentError.value(wire, 'wire', 'unknown WireKw wire'),
      };

  String toWire() => wire;
}

@ZorphyIntent(replaySafe: false)
abstract class \$RootIntent {
  String get productId;
  WireKw get lang;
  double get ratio;
  DateTime? get when;
  Uri? get link;
  Map<String, int> get counts;
  Map<int, String> get keyed;
  Set<String> get tags;
  List<String> get items;
  String? get maybe;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent<T> implements \$RootIntent {
  T get item;
}
''';

/// The same routing shape with a minimal payload, for the behavior test (the
/// rich fixture's wire format is not the point here).
const _minimalHierarchy =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$RootIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent<T> implements \$RootIntent {
  T get item;
}
''';

final _tmpRoot = Directory('test/.intent_decode_tmp');

/// Resolves [source] into a [PolymorphicIr] the way the generator sees a
/// library — resolved analyzer elements, no string scanning.
Future<PolymorphicIr> _resolve(String source) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  File('${fixture.path}/intents.dart').writeAsStringSync(source);
  final libraryPath = '${fixture.path}/intents.dart';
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

// Mirrors the composer's `nodeMapKey`/`_payloads` so the test can feed
// `BoundaryCodecEmitter.usedHelperSpecs` the same inputs the generator uses,
// making `_compose` emit the USED helper set (the real composition, per the
// comment above) instead of the full set — the full set leaks unused helpers
// (e.g. `_boundaryEnumFromWire` on a non-enum hierarchy), which is the #1400
// `unused_element` red.
String _nodeMapKey(ZorphyNodeIr node) =>
    node.qualifiedName.isEmpty ? node.className : node.qualifiedName;

Map<String, List<BoundaryField>> _payloadsFor(PolymorphicIr ir) {
  final result = <String, List<BoundaryField>>{};
  for (final node in ir.nodes.values) {
    final nodeParameters = PolymorphicClassEmitter.bareParameterNames(
      node.typeParameters,
    );
    final seen = <String>{};
    final payload = <BoundaryField>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      final ownerParameters = PolymorphicClassEmitter.bareParameterNames(
        owner.typeParameters,
      );
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) {
          payload.add(
            BoundaryField(
              name: field.name,
              type: PolymorphicClassEmitter.substituteTypeParameters(
                field.emitsQuestionMark ? '${field.type}?' : field.type,
                ownerParameters,
                nodeParameters,
              ),
              isEnum: field.isEnum,
              enumElementTypes: field.enumElementTypes,
              enumWireTypes: field.enumWireTypes,
              wireElementTypes: field.wireElementTypes,
              wireInterfaceCodecs: field.wireInterfaceCodecs,
              wireName: field.wireName,
              ignore: field.isIgnored,
              includeIfNull: field.includeIfNull,
              unknownEnumValue: field.unknownEnumValue,
              defaultValue: PolymorphicClassEmitter.portableConstructorDefault(
                field.constructorDefault,
                selfLowered: node.cleanName,
                staticMemberNames: field.staticMemberNames,
              ),
            ),
          );
        }
      }
    }
    result[_nodeMapKey(node)] = payload;
  }
  return result;
}

List<Method> _usedBoundaryHelpers(PolymorphicIr ir) {
  final nodes = ir.nodes.values.toList();
  return BoundaryCodecEmitter.usedHelperSpecs(
    nodes,
    _payloadsFor(ir),
    additionalNodes: {for (final n in nodes) _nodeMapKey(n)},
    noWidenClassNames: {
      for (final n in nodes)
        if (n.archetype == ArchetypeKind.intent) n.className,
    },
  );
}

/// The emitted surface composed the way the generator composes a library: the
/// intent part plus the boundary-codec helpers and the sentinel pair the
/// decode bodies reference.
String _compose(PolymorphicIr ir) =>
    '${IntentEmitter().emitIntents(ir)}\n\n'
    '${ZorphyEmitter().emitSpecs(_usedBoundaryHelpers(ir))}\n\n'
    '${ZorphyEmitter().emitSpecs(const PolymorphicClassEmitter().sentinelDeclarations())}';

/// The full per-node field payload (own + inherited, type parameters rebound
/// into the receiving scope) keyed by [nodeMapKey] — the same map the real
/// composer builds (`ArchetypeComposer._payloads`), so the helper selection
/// sees the true shapes.
Map<String, List<BoundaryField>> _payloads(PolymorphicIr ir) {
  final result = <String, List<BoundaryField>>{};
  for (final node in ir.nodes.values) {
    final nodeParameters = PolymorphicClassEmitter.bareParameterNames(
      node.typeParameters,
    );
    final seen = <String>{};
    final payload = <BoundaryField>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      final ownerParameters = PolymorphicClassEmitter.bareParameterNames(
        owner.typeParameters,
      );
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) {
          payload.add(
            BoundaryField(
              name: field.name,
              type: PolymorphicClassEmitter.substituteTypeParameters(
                field.emitsQuestionMark ? '${field.type}?' : field.type,
                ownerParameters,
                nodeParameters,
              ),
              isEnum: field.isEnum,
              enumElementTypes: field.enumElementTypes,
              enumWireTypes: field.enumWireTypes,
              wireElementTypes: field.wireElementTypes,
              wireInterfaceCodecs: field.wireInterfaceCodecs,
              wireName: field.wireName,
              ignore: field.isIgnored,
              includeIfNull: field.includeIfNull,
              unknownEnumValue: field.unknownEnumValue,
              defaultValue: PolymorphicClassEmitter.portableConstructorDefault(
                field.constructorDefault,
                selfLowered: node.cleanName,
                staticMemberNames: field.staticMemberNames,
              ),
            ),
          );
        }
      }
    }
    result[nodeMapKey(node)] = payload;
  }
  return result;
}

/// The composed surface using the IR-AWARE helper set the real generator emits
/// (#223 `usedHelperSpecs`), instead of the full `helperSpecs` that also emits
/// helpers the fixture does not reference — an unused helper is an
/// `unused_element` under `dart analyze --fatal-infos` and fails the analyze
/// clean check (the #1400 regression the full set used to trip on).
String _composeUsed(PolymorphicIr ir) {
  final used = BoundaryCodecEmitter.usedHelperSpecs(
    ir.nodes.values.toList(),
    _payloads(ir),
    additionalNodes: ir.nodes.values.map((n) => n.qualifiedName).toSet(),
    noWidenClassNames: {
      for (final node in ir.nodes.values)
        if (node.archetype == ArchetypeKind.intent) node.className,
    },
  );
  return '${IntentEmitter().emitIntents(ir)}\n\n'
      '${ZorphyEmitter().emitSpecs(used)}\n\n'
      '${ZorphyEmitter().emitSpecs(const PolymorphicClassEmitter().sentinelDeclarations())}';
}

/// Writes [source]'s surface into a fresh fixture dir that analyzes it WITH the
/// `*.zorphy.dart` exclusion removed (the PR #1391 merge-result state), and
/// returns that dir. [compose] selects the emitted surface; the analyze test
/// passes [_composeUsed] so the fixture mirrors the real generator's helper
/// selection (#223) rather than the full hand-composed set.
Directory _writeAnalyzeFixture(
  String source,
  PolymorphicIr ir, {
  String Function(PolymorphicIr) compose = _compose,
}) {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('analyze_');
  File('${fixture.path}/intents.dart').writeAsStringSync(source);
  File('${fixture.path}/intents.zorphy.dart')
      .writeAsStringSync("part of 'intents.dart';\n\n${compose(ir)}");
  // No `exclude: lib/**/*.zorphy.dart` — the generated part is analyzed, as
  // the example is once PR #1391 drops its exclusion.
  File('${fixture.path}/analysis_options.yaml')
      .writeAsStringSync('analyzer:\n');
  return fixture;
}

Future<ProcessResult> _runIn(
  String source,
  PolymorphicIr ir,
  String body,
) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('run_');
  File('${fixture.path}/intents.dart').writeAsStringSync(source);
  File('${fixture.path}/intents.zorphy.dart')
      .writeAsStringSync("part of 'intents.dart';\n\n${_compose(ir)}");
  File('${fixture.path}/main.dart').writeAsStringSync(body);
  return Process.run(Platform.resolvedExecutable, [
    'run',
    'main.dart',
  ], workingDirectory: fixture.path);
}

void main() {
  tearDownAll(() {
    if (_tmpRoot.existsSync()) _tmpRoot.deleteSync(recursive: true);
  });

  group('#1400 — the descriptorFor dispatch path declares no dead helper', () {
    test('the descriptorFor branch binds the plain decoder inline and keeps '
        'the presence check', () async {
      final ir = await _resolve(_richHierarchy);
      final out = flatSource(_compose(ir));
      expect(
        out,
        contains('decodeT: (wire) => decodeT(wire) as T'),
        reason:
            'the descriptorFor branch must still bind the plain decoder '
            'inline',
      );
      expect(out, contains('final decodeT = decoders[T]'));
      expect(
        out,
        contains("expected: 'a decoder for T', actual: 'none'"),
        reason: 'the missing-decoder presence check must be preserved',
      );
    });

    test('the generated dispatch part analyzes clean under --fatal-infos '
        'with the exclusion removed', () async {
      // Before the fix this reported
      // `unused_element` on the root dispatch's `boundT`; after the fix the
      // part is clean. This is the merge-result state (PR #1391 drops the
      // example's `.zorphy.dart` exclusion).
      final ir = await _resolve(_richHierarchy);
      final fixture = _writeAnalyzeFixture(
        _richHierarchy,
        ir,
        compose: _composeUsed,
      );
      final result = await Process.run(Platform.resolvedExecutable, [
        'analyze',
        '--fatal-infos',
        '.',
      ], workingDirectory: fixture.path);
      expect(
        result.exitCode,
        0,
        reason:
            'the generated dispatch part must analyze clean under '
            '--fatal-infos\n--- stdout ---\n${result.stdout}\n'
            '--- stderr ---\n${result.stderr}',
      );
      expect(result.stdout, isNot(contains('boundT')));
    });

    test(
      'routing a generic leaf through the root still decodes and round-trips',
      () async {
        final ir = await _resolve(_minimalHierarchy);
        final result = await _runIn(_minimalHierarchy, ir, '''
import 'dart:io';

import 'intents.dart';

void main() {
  Map<String, Object?> decode(Object? raw) =>
      Map<String, Object?>.from(raw as Map);
  // Encode a generic leaf, then route the ENCODED wire through the root
  // dispatch: a broken root dispatch or an incorrect emitted `kind` stamp
  // must fail here, not pass via a hand-built payload. (The static
  // RootIntent.fromWire carries the empty const decoder and cannot decode a
  // generic leaf, so the round trip goes through the root descriptor with
  // the leaf's decoder registered — the same dispatch, decoder supplied.)
  final leaf = LeafIntent<Map<String, Object?>>(
    item: {'cents': 7},
    productId: 'p-1',
  );
  final wired = leaf.toWire();
  stdout.writeln('wiredKind=' + (wired['kind'] ?? '').toString());
  final routed = RootIntent.descriptorFor<Map<String, Object?>>(
    decodeT: decode,
  ).fromWire(wired);
  stdout.writeln('routedOk=' + routed.isOk.toString());
  final decoded = routed.valueOrNull;
  stdout.writeln('isLeaf=' + (decoded is LeafIntent<Map<String, Object?>>).toString());
  stdout.writeln('item=' + (decoded is LeafIntent<Map<String, Object?>>
      ? (decoded.item['cents'] ?? -1).toString()
      : 'n/a'));
  stdout.writeln('pid=' + (decoded is LeafIntent<Map<String, Object?>>
      ? decoded.productId
      : 'n/a'));
  // The missing-decoder presence check on the same encoded wire.
  final missing = RootIntent.descriptorFor<Map<String, Object?>>(
    decodeT: decode,
  ).fromWireWith(wired, <Type, Object? Function(Object?)>{});
  stdout.writeln('missingErr=' + (!missing.isOk).toString());
  stdout.writeln('missingTarget=' +
      missing.fold((value) => 'ok', (error) => error.targetType));
}
''');
        expect(
          result.exitCode,
          0,
          reason: 'emitted program failed\n${result.stderr}',
        );
        expect(result.stdout, contains('wiredKind=leaf_intent'));
        expect(result.stdout, contains('routedOk=true'));
        expect(result.stdout, contains('isLeaf=true'));
        expect(result.stdout, contains('item=7'));
        expect(result.stdout, contains('pid=p-1'));
        expect(result.stdout, contains('missingErr=true'));
        expect(result.stdout, contains('missingTarget=T'));
      },
    );

    test('the generic leaf descriptor pins the root path, the depth bound '
        'and the decoder presence violation', () async {
      final ir = await _resolve(_richHierarchy);
      final out = flatSource(_compose(ir));

      // _boundDecoderLines declares the bounded depth limit the codec contract
      // carries (issue #384).
      expect(out, contains('int maxDepth = 64,'));
      // _genericLeafDecodeBody checks each type parameter's decoder at the
      // root path.
      expect(
        out,
        contains(
          "FieldViolation( path: '/', expected: 'a decoder for T', "
          "actual: 'none', )",
        ),
      );
      // The bound decoder's signal and catch branches report the root path.
      expect(
        out,
        contains(
          "FieldViolation( path: '/', expected: 'T', "
          'actual: _boundaryDescribe(value), )',
        ),
      );
      expect(
        out,
        contains(
          "FieldViolation( path: '/', expected: 'T', "
          'actual: _boundaryDescribe(error), )',
        ),
      );
      // The dispatch node checks the generic leaf's decoder at the
      // discriminator key path and names every concrete tag.
      expect(
        out,
        contains(
          "FieldViolation( path: '/kind', expected: 'a decoder for T', "
          "actual: 'none', )",
        ),
      );
    });

    test('a descriptor-less generic leaf emits the bound decoder at the '
        'discriminator key path', () async {
      final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$RootIntent {
  String get productId;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent<T> implements \$RootIntent {
  String get descriptor;
  String get intentDescriptor;
  T get item;
}
''');
      final out = flatSource(IntentEmitter().emitIntents(ir));

      expect(
        out,
        contains(
          'ZorphyBoundaryResult<T> boundT( Map<String, Object?> wire, '
          '{ ZorphyWireMode mode = ZorphyWireMode.tolerant, int depth = 0, '
          'int maxDepth = 64, })',
        ),
      );
      expect(
        out,
        contains(
          "FieldViolation( path: '/kind', expected: 'a decoder for T', "
          "actual: 'none', )",
        ),
      );
    });

    test('a generic dispatch node reports the expected tags at the '
        'discriminator path', () async {
      final ir = await _resolve('''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$RootIntent<T> {
  T get item;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LeafIntent<T> implements \$RootIntent<T> {
  T get item;
}
''');
      final out = flatSource(IntentEmitter().emitIntents(ir));

      // The intent's own descriptor emits this violation beside the boundary
      // codec's dispatch copy, so the intent copy is pinned by counting both.
      const violation =
          "FieldViolation( path: '/kind', expected: "
          "'String (one of: leaf_intent)', actual: _boundaryDescribe(tag), )";
      expect(violation.allMatches(out).length, 2);
      expect(
        'violations: <FieldViolation>[ FieldViolation('.allMatches(out).length,
        greaterThanOrEqualTo(2),
      );
    });
  });
}
