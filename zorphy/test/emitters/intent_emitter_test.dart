// Regression tests for arrrrny/zorphy#864: a `@ZorphyIntent` declaration's
// own `implements` clause must reach the generated class.
//
// The issue's reproduction is a declaration that promises a kernel contract
// (`abstract class $LoadPriceIntent implements ZfaReplayDeclaringIntent`) while
// the generated class silently drops the clause, so the generated intent is not
// nominally the contract its own declaration said it was.
//
// These are RUNTIME tests: the emitted surface is written into a temporary
// package beside its declarations, compiled by the real Dart VM and executed,
// so nominal conformance (`LoadPriceIntent is KernelContract`) is proven, not
// grepped from a string.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/boundary_codec_emitter.dart';
import 'package:zorphy/src/emission/emitter.dart';
import 'package:zorphy/src/emitters/intent_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Every fixture and emitted program is written under here; a single
/// `tearDownAll` removes it so repeated runs do not accumulate directories.
final _tmpRoot = Directory('test/.intent_emitter_interfaces_tmp');

/// Resolves [sources] into a [PolymorphicIr], exactly the way the generator
/// sees a library — resolved analyzer elements, no string scanning.
Future<PolymorphicIr> _resolve(Map<String, String> sources) async {
  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('fixture_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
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

/// The issue's reproduction: a leaf declaration promises an interface the
/// generator must carry onto the generated class.
const _declaredInterface =
    '''
$_annotationImport
part 'intents.zorphy.dart';

/// The kernel-side contract the declaration promises. `replaySafe` is the
/// decision the intent already emits, so a conforming class owes nothing new.
abstract class KernelContract {
  bool get replaySafe;
}

@ZorphyIntent(replaySafe: true)
abstract class \$LoadPriceIntent implements KernelContract {
  String get sku;
}
''';

/// A hierarchy whose leaf implements both its archetype parent and a plain
/// interface: only the plain interface is a declaration clause to propagate,
/// the `$ProductIntent` edge is the hierarchy the emitter already lowers.
const _hierarchyWithInterface =
    '''
$_annotationImport
part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProductIntent {
  String get productId;
}

abstract class Auditable {
  String get auditTag;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InspectProductIntent implements \$ProductIntent, Auditable {
  String get auditTag;
}
''';

/// Emits [ir]'s intent surface, writes it next to [sources] and runs [body] as
/// a test program, returning the program's stdout.
Future<String> _runEmitted(
  PolymorphicIr ir,
  Map<String, String> sources,
  String body,
) async {
  // The intent surface carries `fromWire`, whose decode bodies call the
  // shared boundary helpers; the production composition supplies them once per
  // library, so this harness mirrors that by appending them here.
  final emitted =
      '${IntentEmitter().emitIntents(ir)}\n\n'
      '${ZorphyEmitter().emitSpecs(BoundaryCodecEmitter.helperSpecs())}';

  final root = _tmpRoot.absolute;
  root.createSync(recursive: true);
  final fixture = root.createTempSync('run_');
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  // The emitted surface is the library's PART, exactly as the generator
  // composes it: the declarations own the imports, the part adds classes. The
  // generated class now names the declaration's interfaces (#864), so the
  // program has to see the declarations library, not just the annotation
  // package.
  File('${fixture.path}/intents.zorphy.dart')
      .writeAsStringSync("part of 'intents.dart';\n\n$emitted");
  final program =
      '''
import 'dart:io';

import 'intents.dart';

void main() {
  stdout.writeln('==BEGIN==');
$body
  stdout.writeln('==END==');
}
''';
  File('${fixture.path}/main.dart').writeAsStringSync(program);

  final result = await Process.run(Platform.resolvedExecutable, [
    'run',
    '${fixture.path}/main.dart',
  ], workingDirectory: fixture.path);
  if (result.exitCode != 0) {
    fail(
      'emitted program failed (exit ${result.exitCode})\n'
      '--- stdout ---\n${result.stdout}\n'
      '--- stderr ---\n${result.stderr}\n'
      '--- emitted ---\n$emitted',
    );
  }
  final out = result.stdout as String;
  final begin = out.indexOf('==BEGIN==');
  final end = out.indexOf('==END==');
  if (begin < 0 || end < 0) {
    fail('emitted program produced no marker block\n$out\n$emitted');
  }
  return out.substring(begin + '==BEGIN=='.length, end).trim();
}

void main() {
  tearDownAll(() {
    final root = _tmpRoot.absolute;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('#864 — declaration interfaces reach the generated intent', () {
    test('the emitted class implements the declaration interface', () async {
      final ir = await _resolve({'intents.dart': _declaredInterface});
      final emitted = IntentEmitter().emitIntents(ir);
      expect(
        emitted,
        contains('implements ZorphyIntentBase, KernelContract'),
        reason:
            'the declaration promised KernelContract; the generated class '
            'must keep that clause',
      );
    });

    test(
      'the emitted intent is nominally a KernelContract at runtime',
      () async {
        final ir = await _resolve({'intents.dart': _declaredInterface});
        final out = await _runEmitted(
          ir,
          {'intents.dart': _declaredInterface},
          '''
  final load = LoadPriceIntent(sku: 's-1');
  // Nominal, not structural: the assignment only compiles when the generated
  // class really implements the interface.
  final KernelContract contract = load;
  stdout.writeln('safe=' + contract.replaySafe.toString());
  stdout.writeln('sku=' + load.sku);
''',
        );
        expect(out, contains('safe=true'));
        expect(out, contains('sku=s-1'));
      },
    );

    test(
      'hierarchy parents are not re-emitted as raw declaration names',
      () async {
        final ir = await _resolve({'intents.dart': _hierarchyWithInterface});
        final emitted = IntentEmitter().emitIntents(ir);
        expect(
          emitted,
          contains('implements ZorphyIntentBase, ProductIntent, Auditable'),
          reason:
              'the archetype parent is lowered to its generated name and the '
              'plain interface is added beside it',
        );
        expect(
          emitted,
          isNot(contains(r'$ProductIntent')),
          reason: 'the raw declaration name must never leak into the output',
        );
      },
    );

    test('the hierarchy leaf is nominally an Auditable at runtime', () async {
      final ir = await _resolve({'intents.dart': _hierarchyWithInterface});
      final out = await _runEmitted(
        ir,
        {'intents.dart': _hierarchyWithInterface},
        '''
  final inspect =
      InspectProductIntent(productId: 'p-1', auditTag: 'a-1');
  final Auditable auditable = inspect;
  final ProductIntent parent = inspect;
  stdout.writeln('audit=' + auditable.auditTag);
  stdout.writeln('parent=' + parent.productId);
''',
      );
      expect(out, contains('audit=a-1'));
      expect(out, contains('parent=p-1'));
    });
  });
}
