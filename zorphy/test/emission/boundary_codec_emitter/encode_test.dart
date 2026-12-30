// Paired test for
// zorphy/lib/src/emission/boundary_codec_emitter/encode.dart:
// a nullable NODE element in a `List`/`Map` toWire emission carries a
// per-element null check (`e == null ? null : e.toWire(...)`) so the generated
// code compiles under null-safety, mirroring the nullability the Set path
// guards (issue #1329). Non-nullable elements and the Set emission are
// unchanged.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

import '../../support/probe_analysis_options.dart';

// ─── string-level emission assertions ───────────────────────────────────────

/// A self-referential holder: the element `Holder?` resolves to the emitted
/// node itself, so it is a known node without a second library entry.
ZorphyNodeIr _holder() => ZorphyNodeIr(
  className: r'$Holder',
  cleanName: 'Holder',
  archetype: ArchetypeKind.entity,
  isSealedRoot: false,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: 'holder',
  principalKeyFields: const [],
);

/// Emits the `toWire` of a holder carrying exactly one [field], whitespace
/// collapsed so assertions pin the tokens the emitter chooses.
///
/// [Holder] is declared a wire element type so the element classifies as a
/// node (as the analyzer-resolved IR does for a real hierarchy) and the
/// element-wise `toWire` path — the buggy one — is exercised.
String _emitField(BoundaryField field) {
  const emitter = BoundaryCodecEmitter();
  final source = ZorphyEmitter().emitSpecs([
    emitter.toWire(_holder(), {
      r'$Holder': [
        BoundaryField(
          name: field.name,
          type: field.type,
          wireElementTypes: const {'Holder'},
        ),
      ],
    }, maxDepth: emitter.maxDepth),
  ]);
  return source.replaceAll(RegExp(r'\s+'), '');
}

/// Like [_emitField] but passes the field through untouched (no forced
/// `wireElementTypes`), so an enum-typed or collection-typed field classifies
/// on its own `[BoundaryField]`.
String _emitFieldPlain(BoundaryField field) {
  const emitter = BoundaryCodecEmitter();
  final source = ZorphyEmitter().emitSpecs([
    emitter.toWire(_holder(), {
      r'$Holder': [field],
    }),
  ]);
  return source.replaceAll(RegExp(r'\s+'), '');
}

void main() {
  test('List<Node?> element gets a per-element null check in toWire', () {
    final tokens = _emitField(
      const BoundaryField(name: 'items', type: 'List<Holder?>?'),
    );
    // The nullable element is guarded per element; the field itself stays a
    // list of wires ending in .toList().
    expect(tokens, contains('(e)=>e==null?null:e.toWire(depth:depth+1)'));
    expect(tokens, contains('.toList()'));
  });

  test('Map<String, Node?> value gets a per-element null check in toWire', () {
    final tokens = _emitField(
      const BoundaryField(name: 'index', type: 'Map<String, Holder?>?'),
    );
    // The nullable VALUE is guarded per entry; the key path is untouched.
    expect(tokens, contains('e==null?null:e.toWire(depth:depth+1)'));
    expect(tokens, contains('MapEntry('));
  });

  test('List<Node> element emission is unchanged (no null check)', () {
    final tokens = _emitField(
      const BoundaryField(name: 'items', type: 'List<Holder>'),
    );
    expect(tokens, contains('(e)=>e.toWire(depth:depth+1)'));
    expect(tokens, isNot(contains('e==null?null:e.toWire')));
  });

  test('Map<String, Node> value emission is unchanged (no null check)', () {
    final tokens = _emitField(
      const BoundaryField(name: 'index', type: 'Map<String, Holder>'),
    );
    expect(tokens, contains('(key,e)=>MapEntry(key,e.toWire(depth:depth+1))'));
    expect(tokens, isNot(contains('e==null?null:e.toWire')));
  });

  test('Set emission is unchanged (no per-element null check added)', () {
    final tokens = _emitField(
      const BoundaryField(name: 'tags', type: 'Set<Holder?>?'),
    );
    // The Set path is deliberately untouched: it keeps its own emission and
    // gains no per-element node null check from this fix.
    expect(tokens, contains('List<Object?>.of'));
    expect(tokens, isNot(contains('(e)=>e==null?null:e.toWire')));
  });

  test('an enhanced enum field encodes EnumName(field).name, not the instance name', () {
    // An enhanced enum may declare its own `name` field; emitting `field.name`
    // would leak that custom value instead of the constant identifier (#1449).
    final tokens = _emitFieldPlain(
      const BoundaryField(name: 'status', type: 'Status', isEnum: true),
    );
    expect(tokens, contains('EnumName(this.status).name'));
    expect(tokens, isNot(contains('this.status.name')));
  });

  test('a non-nullable Set<String?> field emits no element-nullability null guard', () {
    // The guard must key off the SET's nullability (handled by the caller), not
    // the element's, or a non-nullable Set gets `this.tags == null ? null : …`
    // — an unnecessary_null_comparison under --fatal-infos (#1449).
    final tokens = _emitFieldPlain(
      const BoundaryField(name: 'tags', type: 'Set<String?>'),
    );
    expect(tokens, contains('List<Object?>.of'));
    expect(tokens, isNot(contains('==null?null:')));
  });

  test(
    'a nullable enum map key is rejected with a clear diagnostic (#1566)',
    () {
      // A JSON object cannot carry a null key, so the emitter refuses the field
      // instead of emitting `key == null ? null : EnumName(key!).name`, which
      // threw JsonUnsupportedObjectError on encode and dropped the entry on decode.
      // A non-nullable enum key (separate test) is unaffected.
      expect(
        () => _emitFieldPlain(
          const BoundaryField(
            name: 'byKey',
            type: 'Map<Status?, int>',
            enumElementTypes: {'Status'},
          ),
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('nullable enum'),
          ),
        ),
      );
    },
  );

  // ─── compile proof: the generated library compiles under null-safety ──────

  test('a generated List<Node?>? / Map<String, Node?>? toWire compiles under null-safety', () async {
    final library = _generatedProbeLibrary();
    final probe = await _analyzeProbe(library);
    // On the unfixed emitter this fails with the reported
    // "Method 'toWire' cannot be called on ... because it is potentially
    // null"; the fix makes the generated library analyze clean.
    expect(
      probe.exitCode,
      0,
      reason: 'the generated library must analyze clean:\n${probe.output}',
    );
  });
}

// ─── compile-proof helpers ──────────────────────────────────────────────────

/// Generates the `toWire` for a holder carrying the reported nullable
/// `List<Holder?>?` / `Map<String, Holder?>?` fields (plus non-nullable
/// controls) and wraps it in a standalone `Holder` class so the generated code
/// can be compiled. The element is classified as a node via `wireElementTypes`,
/// matching the analyzer-resolved IR of a real hierarchy.
String _generatedProbeLibrary() {
  const emitter = BoundaryCodecEmitter();
  final fields = <String, List<BoundaryField>>{
    r'$Holder': [
      BoundaryField(
        name: 'nullableItems',
        type: 'List<Holder?>?',
        wireElementTypes: const {'Holder'},
      ),
      BoundaryField(
        name: 'nullableIndex',
        type: 'Map<String, Holder?>?',
        wireElementTypes: const {'Holder'},
      ),
      BoundaryField(
        name: 'plainItems',
        type: 'List<Holder>',
        wireElementTypes: const {'Holder'},
      ),
      BoundaryField(
        name: 'plainIndex',
        type: 'Map<String, Holder>',
        wireElementTypes: const {'Holder'},
      ),
    ],
  };
  final methodSource = ZorphyEmitter().emitSpecs([
    emitter.toWire(_holder(), fields, maxDepth: emitter.maxDepth),
  ]);
  return '''
class Holder {
  final List<Holder?>? nullableItems;
  final Map<String, Holder?>? nullableIndex;
  final List<Holder> plainItems;
  final Map<String, Holder> plainIndex;

  Holder({
    this.nullableItems,
    this.nullableIndex,
    this.plainItems = const [],
    this.plainIndex = const {},
  });

$methodSource}
''';
}

/// The repository root, resolved from this test's package config rather than
/// `cwd`, so the probe works from any working directory.
String _repoRoot() {
  final packageConfig = Platform.packageConfig;
  if (packageConfig == null) {
    throw StateError('no package config — run this test via `dart test`');
  }
  var dir = Directory(Uri.parse(packageConfig).toFilePath())
      .parent; // <pkg>/.dart_tool
  while (true) {
    if (File('${dir.path}/zorphy_annotation/pubspec.yaml').existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError(
        'could not locate zorphy_annotation/pubspec.yaml above ${dir.path}',
      );
    }
    dir = parent;
  }
}

/// Writes the generated library [out] into a probe package and analyzes it
/// under `--fatal-infos`; returns the analyzer's exit code and combined output.
/// The generated library is self-contained (a class with a `toWire` method),
/// so it is written verbatim — the annotation barrel is not needed and an
/// unused import would trip the generated-code `unused_import` gate.
/// The probe lives in `Directory.systemTemp` and is removed wholesale on
/// teardown, so it leaves no directory in the source tree and the test runs
/// from any cwd (review comment on #1339).
Future<({int exitCode, String output})> _analyzeProbe(String out) async {
  final repoRoot = _repoRoot();
  final probe = await Directory.systemTemp.createTemp('issue1329_probe_');
  addTearDown(() async {
    if (await probe.exists()) await probe.delete(recursive: true);
  });
  File('${probe.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_nullable_list_map_node_1329\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: ${Uri.file('$repoRoot/zorphy_annotation/').toFilePath()}\n',
  );
  writeProbeAnalysisOptions(probe.path);
  Directory('${probe.path}/lib').createSync();
  File('${probe.path}/lib/emitted.dart').writeAsStringSync(out);
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: probe.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  final analyze = Process.runSync('dart', [
    'analyze',
    '--fatal-infos',
    'lib/emitted.dart',
  ], workingDirectory: probe.path);
  return (
    exitCode: analyze.exitCode,
    output: '${analyze.stdout}${analyze.stderr}',
  );
}
