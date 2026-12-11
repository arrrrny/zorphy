// Paired test for lib/src/emission/archetype_composer.dart: the composer is
// the only bridge from the parser IR to the emitter's `PolymorphicField`, so a
// redaction dropped here leaks no matter how correct the emitter is.
//
// The redacted field is declared on the PARENT and inherited by the child: the
// child's `toString()` is where the emitter unions ancestor fields, so the
// flag must survive that union as well as the copy.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<String> _compose(String source) async {
  final root = Directory('test/.compose_969_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() => fixture.deleteSync(recursive: true));
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final out = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return out;
}

void main() {
  group('zorphy#969 — the composer forwards @ZorphyRedacted()', () {
    late String out;

    setUpAll(() async {
      out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $BaseRecord {
  String get id;

  @ZorphyRedacted()
  String get secret;
}

@ZorphyValue()
class $ChildRecord implements $BaseRecord {
  final String id;

  const $ChildRecord({required this.id});
}
''',
      );
    });

    test('an inherited redacted field is masked in the child toString', () {
      expect(out, contains('secret: <redacted>'));
      expect(
        out,
        isNot(contains(r'secret: ${secret}')),
        reason: 'the secret is interpolated into toString',
      );
    });

    test('an inherited ordinary field keeps its interpolation', () {
      expect(out, contains(r'id: ${id}'));
    });
  });

  group('zorphy#1009 review — composite principal keys are not keyed-diff '
      'identities', () {
    ZorphyFieldIr fld(String name, String type) =>
        ZorphyFieldIr(name: name, type: type);

    ZorphyNodeIr entity(
      String className, {
      List<ZorphyFieldIr> fields = const [],
      List<String> principalKeyFields = const ['id'],
    }) => ZorphyNodeIr(
      className: className,
      qualifiedName: 'test.dart#$className',
      cleanName: className,
      archetype: ArchetypeKind.entity,
      isSealedRoot: true,
      isAbstractIntermediate: false,
      isConcreteLeaf: true,
      superTypes: const [],
      directSubTypes: const [],
      allConcreteLeaves: const [],
      discriminatorKey: 'discriminator',
      discriminatorValue: className.toLowerCase(),
      principalKeyFields: principalKeyFields,
      fields: fields,
      typeParameters: const [],
    );

    String composeTwo(ZorphyNodeIr item) {
      final cart = entity(
        'Cart',
        fields: [fld('id', 'String'), fld('items', 'List<Item>')],
      );
      return const ArchetypeComposer().compose(
        PolymorphicIr(
          nodes: {
            for (final node in [item, cart]) node.qualifiedName: node,
          },
          roots: [item, cart],
          diagnostics: const [],
        ),
      );
    }

    test('a composite-key element list keeps the wholesale replacement', () {
      final out = composeTwo(
        entity(
          'Item',
          fields: [fld('sellerId', 'String'), fld('sku', 'String')],
          principalKeyFields: const ['sellerId', 'sku'],
        ),
      );
      expect(out, contains(r'PatchValue<List<Item>>.set(next.items)'));
      expect(out, isNot(contains('ListPatchDelta.diffKeyed')));
    });

    test('a JSON-native scalar key keeps the keyed diff', () {
      final out = composeTwo(entity('Item', fields: [fld('id', 'String')]));
      expect(out, contains('ListPatchDelta.diffKeyed'));
    });

    test('a non-JSON-native principal key keeps the wholesale replacement', () {
      final out = composeTwo(
        entity(
          'Item',
          fields: [fld('at', 'DateTime')],
          principalKeyFields: const ['at'],
        ),
      );
      expect(out, contains(r'PatchValue<List<Item>>.set(next.items)'));
      expect(out, isNot(contains('ListPatchDelta.diffKeyed')));
    });
  });
}
