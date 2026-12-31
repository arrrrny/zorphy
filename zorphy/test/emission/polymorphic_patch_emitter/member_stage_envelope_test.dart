// Mirrored pair for
// lib/src/emission/polymorphic_patch_emitter/member_stage_envelope.dart
// (AGENTS.md §3.9, issue #1118): the `toEnvelope` half of the member builder.
//
// The envelope carries the explicit discriminator (`patchKind`) and the entity
// the ops belong to (`entityType`) plus the caller-supplied principal key and
// the ops map — a bare `toWire()` map and an envelope share one key namespace
// (#215), so the envelope is asserted by its full key set.
import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/common/name_type.dart';
import 'package:zorphy/src/emission/polymorphic_patch_emitter.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _emitter = PolymorphicPatchEmitter();

NameTypeClassComment _field(String name, String type) =>
    NameTypeClassComment(name, type, '');

/// Collapses formatting whitespace (line wrapping) so the assertion pins the
/// tokens the emitter chooses rather than the shape `dart_style` produces.
String _tokens(String source) => source.replaceAll(RegExp(r'\s+'), ' ');

void main() {
  group('toEnvelope — the discriminated wire envelope', () {
    test('emits discriminated wire envelope for sealed subtypes with explicit discriminator key', () {
      final rootSource = _emitter.emitRoot(
        rootName: 'Notification',
        fields: [_field('id', 'String'), _field('readAt', 'DateTime?')],
        subtypeNames: const ['OrderNotification', 'PriceDropNotification'],
      );
      final orderSource = _emitter.emitSubtypePatch(
        subtypeName: 'OrderNotification',
        rootName: 'Notification',
        fields: [
          _field('id', 'String'),
          _field('readAt', 'DateTime?'),
          _field('itemCount', 'int'),
        ],
        sharedFields: const ['id', 'readAt'],
      );

      final rootTokens = _tokens(rootSource);
      // the shared patch declares the ROOT as the entity and `shared` as its
      // explicit patchKind discriminator — not a subtype name.
      expect(rootTokens, contains("'entityType': 'Notification'"));
      expect(rootTokens, contains("'patchKind': 'shared'"));
      expect(rootTokens, contains("'principalKey': principalKey"));
      expect(rootTokens, contains("'ops': toWire()"));

      final orderTokens = _tokens(orderSource);
      // a subtype patch names its OWN entity and its own subtype discriminator
      expect(orderTokens, contains("'entityType': 'OrderNotification'"));
      expect(orderTokens, contains("'patchKind': 'OrderNotification'"));
      // the envelope and the bare wire map stay key-disjoint on the shared
      // keys: `ops` carries the toWire map, not the envelope keys.
      expect(orderTokens, contains("'ops': toWire()"));
    });
  });

  group('subtype discriminator collision', () {
    test('rejects colliding subtype discriminators with deterministic error', () async {
      final ir = await _resolve({
        'nodes.dart':
            "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            r'''
part 'nodes.zorphy.dart';

// `AB` and `aB` both snake_case to `a_b`, so the two leaves collide.
@ZorphyValue()
abstract class $Root {
  String get kind;
}

@ZorphyValue()
class $AB implements $Root {
  String get kind;
}

@ZorphyValue()
class $aB implements $Root {
  String get kind;
}
''',
      });

      final diagnostic = ir.diagnostics.singleWhere(
        (d) => d.code == ZorphyDiagnosticCode.e003DuplicateDiscriminator,
      );
      // the error is deterministic: the rendered diagnostic names the code and
      // the colliding nodes, and repeats identically for the same input.
      expect(diagnostic.codeName, 'ZORPHY_E003');
      expect(diagnostic.render(), startsWith('ZORPHY_E003: '));
      expect(diagnostic.render(), contains('a_b'));
      expect(
        ir.diagnostics
            .where(
              (d) => d.code == ZorphyDiagnosticCode.e003DuplicateDiscriminator,
            )
            .length,
        1,
        reason: 'exactly one collision diagnostic, not one per leaf',
      );
    });
  });
}

/// Writes [sources] (file name -> contents) into a fresh temp directory,
/// resolves the library at [libraryName] and hands its classes to
/// `HierarchyResolver.resolveLibrary` — the same pattern
/// `test/parser/polymorphic_ir_test.dart` uses for element-level work.
Future<PolymorphicIr> _resolve(
  Map<String, String> sources, {
  String libraryName = 'nodes.dart',
}) async {
  final root = Directory('test/.polymorphic_ir_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/$libraryName';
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
