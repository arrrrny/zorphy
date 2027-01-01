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
import 'package:zorphy/src/emission/emission_name_helpers.dart';
import 'package:zorphy/src/plugin/zorphy_plugin.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy/src/shared_part_builder.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<String> _compose(String source) async {
  final root = Directory('test/.compose_969_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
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

const _loadPhaseSource = r'''
part 'load_phase.zorphy.dart';

@ZorphyUnion()
abstract class $LoadPhase {
  factory $LoadPhase.loading() = $LoadPhaseLoading;
  factory $LoadPhase.ready(int percent) = $LoadPhaseReady;
}

class $LoadPhaseLoading implements $LoadPhase {
  const $LoadPhaseLoading();
}

class $LoadPhaseReady implements $LoadPhase {
  final int percent;
  const $LoadPhaseReady(this.percent);
}
''';

const _probeDocSource = r'''
import 'load_phase.dart';

part 'probe_doc.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;
  LoadPhase get loadPhase;
}
''';

/// Composes the part body of the ENTITY library in a two-library graph the way
/// `_ZorphySharedPartBuilder.build` does: re-root at the library's topmost
/// local node, scope the top-level surfaces to the nodes it declares, and pass
/// the imported-contract visibility the builder derives from the library's
/// import combinators.
///
/// The union root lives in `load_phase.dart`; `probe_doc.dart` imports it.
Future<String> _composeEntityOfTwoLibraryGraph({
  String unionSource = _loadPhaseSource,
  String entitySource = _probeDocSource,
}) async {
  final root = Directory('test/.compose_1084_tmp').absolute;
  root.createSync(recursive: true);
  addTearDown(() => root.deleteSync(recursive: true));
  final fixture = root.createTempSync('fixture_');
  final unionPath = '${fixture.path}/load_phase.dart';
  final entityPath = '${fixture.path}/probe_doc.dart';
  File(unionPath).writeAsStringSync('$_annotationImport$unionSource');
  File(entityPath).writeAsStringSync('$_annotationImport$entitySource');
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final union =
      await collection
              .contextFor(unionPath)
              .currentSession
              .getResolvedLibrary(unionPath)
          as ResolvedLibraryResult;
  final entity =
      await collection
              .contextFor(entityPath)
              .currentSession
              .getResolvedLibrary(entityPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibraries([
    union.element,
    entity.element,
  ]);
  final prefix = '${entity.element.uri}#';
  bool isLocal(ZorphyNodeIr node) => node.qualifiedName.startsWith(prefix);
  final localRoots = <ZorphyNodeIr>[];
  for (final root in ir.roots) {
    void collect(ZorphyNodeIr node, ZorphyNodeIr? parent) {
      if (isLocal(node) && (parent == null || !isLocal(parent))) {
        localRoots.add(node);
      }
      for (final child in node.directSubTypes) {
        collect(child, node);
      }
    }

    collect(root, null);
  }
  final out = const ArchetypeComposer().compose(
    PolymorphicIr(
      nodes: ir.nodes,
      roots: localRoots,
      diagnostics: ir.diagnostics,
    ),
    onlyNodeQualNames: <String>{
      for (final node in ir.nodes.values)
        if (isLocal(node)) node.qualifiedName,
    },
    visibleMockContracts: visibleMockContracts(entity.element, ir),
  );
  await collection.dispose();
  return out;
}

ZorphyFieldIr _handField(String name, String type) =>
    ZorphyFieldIr(name: name, type: type);

ZorphyNodeIr _handNode(
  String className, {
  ArchetypeKind archetype = ArchetypeKind.value,
  List<ZorphyFieldIr> fields = const [],
  String? intentName,
}) => ZorphyNodeIr(
  className: className,
  qualifiedName: 'test.dart#$className',
  cleanName: concreteTypeName(className),
  archetype: archetype,
  isSealedRoot: true,
  isAbstractIntermediate: false,
  isConcreteLeaf: true,
  superTypes: const [],
  directSubTypes: const [],
  allConcreteLeaves: const [],
  discriminatorKey: 'kind',
  discriminatorValue: concreteTypeName(className).toLowerCase(),
  principalKeyFields: const [],
  fields: fields,
  intentName: intentName,
  replaySafe: archetype == ArchetypeKind.intent ? true : null,
);

/// One value root and one intent root, each carrying a field of the same
/// foreign contract, so a single compose exercises both emit sites.
PolymorphicIr _handBuiltIr() {
  final nodes = [
    _handNode(r'$Wallet', fields: [_handField('balance', 'ZfaMoney')]),
    _handNode(
      r'$NoteIntent',
      archetype: ArchetypeKind.intent,
      fields: [_handField('balance', 'ZfaMoney')],
      intentName: 'note',
    ),
  ];
  return PolymorphicIr(
    nodes: {for (final node in nodes) node.qualifiedName: node},
    roots: nodes,
    diagnostics: const [],
  );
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

  group('zorphy#996 — the <Entity>Indexes registry name is reserved', () {
    test('a model class named like the registry is refused', () async {
      await expectLater(
        _compose(
          '$_annotationImport'
          r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex(#price)
abstract class $Listing {
  String get id;
  int get price;
}

@ZorphyValue()
abstract class $ListingIndexes {
  String get name;
}
''',
        ),
        throwsArgumentError,
      );
    });
  });

  group('zorphy#1187 — the <Root>WireCodecs table name is reserved', () {
    test('a model class named like the table is refused', () async {
      await expectLater(
        _compose(
          '$_annotationImport'
          r'''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class $CartIntent {
  String get cartId;
}

@ZorphyIntent(replaySafe: true)
abstract class $AddToCartIntent implements $CartIntent {
  String get sku;
}

@ZorphyValue()
abstract class $CartIntentWireCodecs {
  String get name;
}
''',
        ),
        throwsArgumentError,
      );
    });
  });

  group('@ZorphyMock hints are lifted into the emitter mockSeeds map', () {
    /// The composed section for [className].
    String section(String out, String className) {
      final start = out.indexOf('class $className {');
      expect(start, isNot(-1), reason: 'no $className in:\n$out');
      final end = out.indexOf('\nclass ', start + 1);
      return out.substring(start, end == -1 ? out.length : end);
    }

    Future<String> composeVariants(String bAnnotations) => _compose(
      '$_annotationImport'
      '''
part 'nodes.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class \$Node {
  factory \$Node.a(String label) = \$A;
  factory \$Node.b(String label) = \$B;
}

class \$A implements \$Node {
  @ZorphyMock(example: 'from-a')
  final String label;

  const \$A(this.label);
}

class \$B implements \$Node {
$bAnnotations
  final String label;

  const \$B(this.label);
}
''',
    );

    test(
      'an unambiguous hint applies wherever that field name is seeded',
      () async {
        final out = await composeVariants('');
        expect(section(out, 'AMockData'), contains("'from-a'"));
        expect(
          section(out, 'BMockData'),
          contains("'from-a'"),
          reason: 'the hint is name-keyed across the hierarchy',
        );
      },
    );

    test('conflicting hints on two nodes are not lifted', () async {
      final out = await composeVariants("  @ZorphyMock(example: 'from-b')");
      expect(section(out, 'AMockData'), contains("'from-a'"));
      expect(
        section(out, 'BMockData'),
        contains("'from-b'"),
        reason: 'each node keeps its own hint instead of a shared one',
      );
      expect(section(out, 'BMockData'), isNot(contains("'from-a'")));
    });
  });

  group('arrrrny/zorphy#802/#803 — one pointer literal per composed field', () {
    test(
      'the patch and the descriptor read the entity pointer constant',
      () async {
        // The composer is what makes the allocation available to the two
        // consumers that are NOT the entity class: the patch's `changedPaths`
        // (#1001) and the descriptor's key violations (#997). Both are sibling
        // declarations, so both must reference `<Entity>.<field>Pointer` — a
        // fresh `'/id'` there is the duplicate literal #803 forbids.
        final out = await _compose(
          '$_annotationImport'
          r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Product {
  String get id;
  double get price;
}
''',
        );

        expect(out, contains("static const String idPointer = '/id';"));
        expect(out, contains("static const String pricePointer = '/price';"));
        // The synthesised patch and descriptor never re-emit the literal: the
        // composed library carries it exactly once, in the declaration.
        expect("'/id'".allMatches(out).length, 1);
        expect("'/price'".allMatches(out).length, 1);
        expect(out, contains('Product.idPointer'));
        expect(out, contains('Product.pricePointer'));
      },
    );
  });

  group('zorphy#1001 — a keyed list element selects the keyed patch delta', () {
    // `_elementKeyFor` derives the element type from the `List<…>` spelling and
    // looks the node up in the IR; a mutant that shifts the offset silently
    // drops the list back to wholesale replacement, which no runtime test of
    // the delta itself can see.
    test('a List of a principal-key entity diffs with diffKeyed', () async {
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class $Item {
  String get id;
}

@ZorphyEntity()
abstract class $Cart {
  List<Item> get items;
}
''',
      );

      expect(out, contains('ListPatchDelta.diffKeyed'));
      expect(out, contains('keyOf: (element) => element.principalKey'));
    });

    test('a List of an unkeyed element type stays wholesale', () async {
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Tag {
  String get label;
}

@ZorphyEntity()
abstract class $Cart {
  List<Tag> get tags;
}
''',
      );

      expect(out, isNot(contains('ListPatchDelta.diffKeyed')));
    });
  });

  group('@ZorphyMock hints reach the mock emitter (zorphy#1073)', () {
    test('an unambiguous hint is lifted into the hierarchy seed map', () async {
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class $Hinted {
  @ZorphyMock(example: 'seeded')
  String get label;
}
''',
      );

      expect(out, contains("'seeded'"));
    });

    test(
      'an ambiguous hint is left to each node instead of overwriting it',
      () async {
        // Same field name, different hints on two variants: one shared seed
        // would give both nodes the same literal, so the composer must drop the
        // ambiguous entry and let each node's own IR hint decide.
        final out = await _compose(
          '$_annotationImport'
          r'''
part 'nodes.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class $Shape {
  factory $Shape.circle() = $Circle;
  factory $Shape.square() = $Square;
}

class $Circle implements $Shape {
  @ZorphyMock(example: 'circle')
  final String value;

  const $Circle({this.value = ''});
}

class $Square implements $Shape {
  @ZorphyMock(example: 'square')
  final String value;

  const $Square({this.value = ''});
}
''',
        );

        expect(out, contains("'circle'"));
        expect(out, contains("'square'"));
      },
    );
  });

  group('zorphy#1060/#1085 — every emittable node receives a codec', () {
    test('a generic dispatch child and its generic leaf both decode', () async {
      // `_walkCodec` is no longer fail-closed on a generic node (#1060): a
      // generic DISPATCH child re-declares its type parameters on `fromWire`
      // and forwards its decoder to the generic leaf it routes to.
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $Node {}

@ZorphyValue()
abstract class $Box<T> implements $Node {}

@ZorphyValue()
abstract class $Filled<T> implements $Box<T> {}
''',
      );

      expect(
        out,
        contains('static ZorphyBoundaryResult<Box<T>> fromWire<T>('),
        reason: 'the generic dispatch child decodes through a bounded codec',
      );
      expect(
        out,
        contains('static ZorphyBoundaryResult<Filled<T>> fromWire<T>('),
        reason: 'the generic leaf decodes through its own bounded codec',
      );
      expect(
        out,
        contains('Filled.fromWire<T>('),
        reason: 'the generic dispatch child forwards its decoder to its leaf',
      );
    });
  });

  group('arrrrny/zorphy#1084 — an imported union root is a mock contract', () {
    test(
      'the entity part seeds a union root declared in another library',
      () async {
        final out = await _composeEntityOfTwoLibraryGraph();

        expect(out, contains('LoadPhaseMockData.single'));
        expect(out, isNot(contains('has no seedable value: loadPhase')));
      },
    );

    test(
      'a show combinator that hides the mock factory keeps the fallback',
      () async {
        final out = await _composeEntityOfTwoLibraryGraph(
          entitySource: _probeDocSource.replaceFirst(
            "import 'load_phase.dart';",
            "import 'load_phase.dart' show LoadPhase;",
          ),
        );

        expect(out, isNot(contains('LoadPhaseMockData')));
        expect(out, contains('has no seedable value: loadPhase'));
      },
    );
  });

  group('the mock seeder prefers resolved enum metadata', () {
    test(
      'a local enum is not reclassified by an imported clean name',
      () async {
        final out = await _composeEntityOfTwoLibraryGraph(
          unionSource: r'''
part 'load_phase.zorphy.dart';

@ZorphyValue()
abstract class $Status {
  String get code;
}
''',
          entitySource: r'''
import 'load_phase.dart';

part 'probe_doc.zorphy.dart';

enum Status { ready }

@ZorphyEntity(principalKey: #id)
abstract class $ProbeDoc {
  String get id;
  Status? get status;
}
''',
        );

        expect(out, contains('Status.values[seed % Status.values.length]'));
        expect(out, isNot(contains('StatusMockData')));
      },
    );
  });

  group('foreign mock contracts reach both emit sites', () {
    // arrrrny/zorphy#1262: `compose` forwards the set to the class fragments
    // (value/entity/state hierarchies) AND to the intent tail. One seed per
    // site proves both forwards.
    test('a value root and an intent root both seed the contract', () {
      final out = const ArchetypeComposer().compose(
        _handBuiltIr(),
        foreignMockContracts: {'ZfaMoney'},
      );

      expect(
        RegExp(r'ZfaMoneyMockData\.single\(').allMatches(out).length,
        2,
        reason: 'one seed in the value mock, one in the intent mock',
      );
    });
  });

  group('arrrrny/zorphy#1691 — mutation-scope registration guards', () {
    test('compose with only providedImportUris set (registry null) early-returns like the plain call', () {
      // archetype_composer.dart:341 returns the partial `composed` when EITHER
      // pluginRegistry or providedImportUris is null (the || form). An && mutant
      // would fall through to the registry/import block with a null registry and
      // differ (or throw), so the one-null case must equal the plain call.
      final plain = const ArchetypeComposer().compose(_handBuiltIr());
      final withUrisOnly = const ArchetypeComposer().compose(
        _handBuiltIr(),
        providedImportUris: {'example.com/uri'},
      );
      expect(
        withUrisOnly,
        plain,
        reason:
            'one-null must early-return, not fall through with a null registry',
      );
    });

    test('compose with a registry and null providedImportUris does not run import diagnostics (guard)', () {
      // archetype_composer.dart:341 returns early when EITHER registry or
      // providedImportUris is null (the || form); 344+ is _withImportDiagnostics.
      // A registry-set + uris-null call must early-return and not fall through
      // into _withImportDiagnostics with a null import set (the && mutant does).
      const registry = PluginRegistry();
      expect(
        () =>
            const ArchetypeComposer(registry: registry).compose(_handBuiltIr()),
        returnsNormally,
        reason: 'registry-set + uris-null must early-return, not fall through with a null import set',
      );
      // with uris present it proceeds past the guard and still returns normally
      expect(
        () => const ArchetypeComposer(registry: registry)
            .compose(_handBuiltIr(), providedImportUris: {'example.com/uri'}),
        returnsNormally,
      );
    });

    test('a rich composition emits the codec helper classes and wire codec table', () async {
      // The list.clear mutant empties `codecNodes` (dropping every spread) and
      // a removeVoidCall2 mutant drops the `_addCodecHelperFragments` call;
      // both wipe the top-level helper fragment — the `<Name>Lenses` and
      // `<Name>Fields` classes that ONLY that fragment emits. The class-level
      // `fromWire`/`toWire` ride the class emitters and cannot observe an
      // empty `codecNodes`, so the assertions must name the helper classes.
      // A second removeVoidCall2 mutant drops
      // `_addWireCodecTableFragments`, which only that call emits: the
      // `<Root>WireCodecs` table.
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'rich.zorphy.dart';

@ZorphyUnion()
abstract class $Shape {
  factory $Shape.circle(double r) = $ShapeCircle;
  factory $Shape.square(int s) = $ShapeSquare;
}

class $ShapeCircle implements $Shape {
  final double r;
  const $ShapeCircle(this.r);
}

class $ShapeSquare implements $Shape {
  final int s;
  const $ShapeSquare(this.s);
}

@ZorphyEntity(principalKey: #id)
class $Thing {
  String get id;
  $Shape get shape;
}
''',
      );
      expect(
        out,
        contains('fromWire'),
        reason: 'codec helpers present (codecNodes non-empty)',
      );
      expect(out, contains('toWire'), reason: 'codec encode helpers present');
      expect(
        out,
        contains('final class ThingLenses'),
        reason: '_addCodecHelperFragments emitted the <Name>Lenses class',
      );
      expect(
        out,
        contains('abstract final class ThingFields'),
        reason: '_addCodecHelperFragments emitted the <Name>Fields class',
      );
      expect(
        out,
        contains('final class ShapeWireCodecs'),
        reason:
            '_addWireCodecTableFragments emitted the <Root>WireCodecs table',
      );
    });
  });
}
