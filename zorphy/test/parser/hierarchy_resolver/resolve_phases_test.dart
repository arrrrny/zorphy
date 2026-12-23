// Paired test for lib/src/parser/hierarchy_resolver/resolve_phases.dart: the
// `@ZorphyMock(example: …)` lowering must hand the emitter Dart literals, not
// analyzer constant objects, and an example it cannot lower must never abort
// library resolution (arrrrny/zorphy#1076).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [source] the way the generator sees it and hands back the IR.
Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.resolve_phases_1076_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/nodes.dart';
  File(path).writeAsStringSync(source);
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

/// The `@ZorphyMock` hint of each field on `$Probe`, keyed by field name.
Future<Map<String, ZorphyMock?>> _hints(String fields) async {
  final ir = await _resolve(
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

enum Tier { free, pro }

@ZorphyEntity(principalKey: #id)
abstract class \$Probe {
  String get id;

$fields
}
''',
  );
  final node = ir.nodeFor(r'$Probe')!;
  return {for (final field in node.fields) field.name: field.mockHint};
}

ZorphyFieldIr _field(PolymorphicIr ir, String node, String name) =>
    ir.nodeFor(node)!.fields.singleWhere((field) => field.name == name);

void main() {
  group('@ZorphyMock lowering (zorphy#1076)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

enum Tier { free, paid }

@ZorphyValue()
abstract class \$Doc {
  @ZorphyMock(example: Tier.free)
  Tier get tier;

  @ZorphyMock(preset: 'email', example: Tier.free)
  String get email;

  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  @ZorphyMock(example: {7, 8})
  Set<int> get tags;

  @ZorphyMock(example: {1: 10})
  Map<int, int> get prices;

  @ZorphyMock(example: 'plain')
  String get label;
}
''',
      );
    });

    test('a non-literal example is dropped instead of aborting resolution', () {
      expect(_field(ir, r'$Doc', 'tier').mockHint, isNull);
    });

    test('a usable preset survives a non-literal example', () {
      final hint = _field(ir, r'$Doc', 'email').mockHint!;
      expect(hint.preset, 'email');
      expect(hint.example, isNull);
    });

    test('list elements are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'numbers').mockHint!.example, [7, 8]);
    });

    test('set elements are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'tags').mockHint!.example, {7, 8});
    });

    test('map keys and values are lowered to Dart literals', () {
      expect(_field(ir, r'$Doc', 'prices').mockHint!.example, {1: 10});
    });

    test('a scalar example is unchanged', () {
      expect(_field(ir, r'$Doc', 'label').mockHint!.example, 'plain');
    });
  });

  group('@ZorphyMock(example:) lowers to Dart literals', () {
    test('a scalar example is unchanged', () async {
      final hints = await _hints('  @ZorphyMock(example: 7)\n  int get count;');
      expect(hints['count']?.example, 7);
    });

    test('a list example decodes its elements', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: [7, 8])\n  List<int> get numbers;',
      );
      expect(hints['numbers']?.example, [7, 8]);
    });

    test('a set example decodes its elements', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: {7, 8})\n  Set<int> get ids;',
      );
      expect(hints['ids']?.example, {7, 8});
    });

    test('a map example decodes keys and values', () async {
      final hints = await _hints(
        "  @ZorphyMock(example: {1: 'a', 2: 'b'})\n  Map<int, String> get labels;",
      );
      expect(hints['labels']?.example, {1: 'a', 2: 'b'});
    });

    test('nesting recurses through collections', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: [[1], [2, 3]])\n  List<List<int>> get matrix;',
      );
      expect(hints['matrix']?.example, [
        [1],
        [2, 3],
      ]);
    });
  });

  group('a non-finite double example is a constant, not a literal', () {
    test('double.nan leaves the example absent', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: double.nan)\n  double get ratio;',
      );
      // The emitter renders `NaN` as an identifier, which does not exist:
      // dropping the example keeps the field's normal seeding.
      expect(hints['ratio']?.example, isNull);
    });

    test('double.infinity inside a collection drops the whole example', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: [double.infinity])\n  List<double> get bounds;',
      );
      expect(hints['bounds']?.example, isNull);
    });

    test('a finite double still lowers', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: 1.5)\n  double get ratio;',
      );
      expect(hints['ratio']?.example, 1.5);
    });
  });

  group('an example that is not a literal never aborts resolution', () {
    test('an enum constant leaves the example absent', () async {
      final hints = await _hints(
        '  @ZorphyMock(example: Tier.free)\n  Tier get tier;',
      );
      // An unsupported example with no preset is no hint at all: the field
      // keeps normal type-derived seeding.
      expect(hints['tier']?.example, isNull);
      expect(hints['tier']?.preset, isNull);
    });

    test('a usable preset survives the unsupported example', () async {
      final hints = await _hints(
        "  @ZorphyMock(preset: 'email', example: Tier.free)\n  String get email;",
      );
      expect(hints['email']?.preset, 'email');
      expect(hints['email']?.example, isNull);
    });

    test(
      'a collection with one unsupported element drops the example',
      () async {
        final hints = await _hints(
          '  @ZorphyMock(example: [Tier.free])\n  List<Tier> get tiers;',
        );
        expect(hints['tiers']?.example, isNull);
      },
    );
  });

  group('diagnostic helpers that moved here with #1026', () {
    test('a non-prefixed archetype diagnostic carries its location', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class Probe {
  String get id;
}
''',
      );

      final diagnostic = ir.diagnostics.singleWhere(
        (diagnostic) =>
            diagnostic.code == ZorphyDiagnosticCode.e001MissingPrincipalKey,
      );
      expect(diagnostic.line, isNotNull);
      expect(diagnostic.column, isNotNull);
      expect(diagnostic.message, contains('nodes.dart'));
    });

    test('a mixed-archetype diagnostic names both archetypes', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Money {
  int get cents;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Order implements \$Money {
  String get id;
}
''',
      );

      final mixed = ir.diagnostics.singleWhere(
        (diagnostic) =>
            diagnostic.code == ZorphyDiagnosticCode.e002MixedArchetypes,
      );
      expect(mixed.message, contains('@ZorphyEntity'));
      expect(mixed.message, contains('@ZorphyValue'));
    });
  });

  group('nested @ZorphyIndex.path validation (issue #1275)', () {
    test('a valid nested @ZorphyValue getter path has no E007', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''',
      );
      expect(
        ir.diagnostics.where(
          (d) => d.code == ZorphyDiagnosticCode.e007InvalidIndex,
        ),
        isEmpty,
      );
      expect(ir.nodeFor(r'$PriceSnapshot')!.indexes.single.fields, [
        'current.observedAtMillis',
      ]);
      final segments = ir
          .nodeFor(r'$PriceSnapshot')!
          .indexes
          .single
          .pathSegments['current.observedAtMillis']!;
      expect(segments.map((segment) => segment.name), [
        'current',
        'observedAtMillis',
      ]);
      expect(segments.first.isNullable, isFalse);
    });

    test(
      'a nullable intermediate keeps its nullability in the index IR',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent? get current;
}
''',
        );
        expect(
          ir.diagnostics.where(
            (d) => d.code == ZorphyDiagnosticCode.e007InvalidIndex,
          ),
          isEmpty,
        );
        final segments = ir
            .nodeFor(r'$PriceSnapshot')!
            .indexes
            .single
            .pathSegments['current.observedAtMillis']!;
        expect(segments.first.isNullable, isTrue);
        expect(segments.last.isNullable, isFalse);
      },
    );

    test('an unknown leaf getter reports E007', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$PriceCurrent {
  int get observedAtMillis;
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.missing'])
abstract class \$PriceSnapshot {
  String get id;
  \$PriceCurrent get current;
}
''',
      );
      final e007 = ir.diagnostics.singleWhere(
        (d) => d.code == ZorphyDiagnosticCode.e007InvalidIndex,
      );
      expect(e007.message, contains('current.missing'));
      expect(e007.message, contains('no instance getter "missing"'));
    });

    test('a non-@ZorphyValue intermediate type reports E007', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

class Plain {
  final int observedAtMillis;
  const Plain(this.observedAtMillis);
}

@ZorphyEntity(principalKey: #id)
@ZorphyIndex.path(['current.observedAtMillis'])
abstract class \$PriceSnapshot {
  String get id;
  Plain get current;
}
''',
      );
      final e007 = ir.diagnostics.singleWhere(
        (d) => d.code == ZorphyDiagnosticCode.e007InvalidIndex,
      );
      expect(e007.message, contains('not a @ZorphyValue type'));
    });

    test('a component listed twice reports E007', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
@ZorphyIndex([#id, #id], name: 'dup')
abstract class \$PriceSnapshot {
  String get id;
}
''',
      );
      final e007 = ir.diagnostics.singleWhere(
        (d) => d.code == ZorphyDiagnosticCode.e007InvalidIndex,
      );
      expect(e007.message, contains('more than once'));
      expect(e007.message, contains('"id"'));
    });
  });
  group('intent identity inheritance (zorphy#1273)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$RootIntent {
  String get target;
  String get requestSlots;
}

@ZorphyIntent(replaySafe: true)
abstract class \$InheritingIntent implements \$RootIntent {
  String get note;
}

@ZorphyIntent(replaySafe: true, identity: [#refreshKey])
abstract class \$RedeclaringIntent implements \$RootIntent {
  String get refreshKey;
}

@ZorphyIntent(replaySafe: true)
abstract class \$UnscopedIntent {
  String get target;
}
''',
      );
    });

    test('a leaf with no identity inherits the ancestor selection whole', () {
      final leaf = ir.nodeFor(r'$InheritingIntent')!;

      expect(leaf.identityFields, ['target']);
      expect(
        leaf.identityFields,
        isNot(contains('note')),
        reason: 'inheritance is the parent list, not the parent list plus mine',
      );
    });

    test('a leaf that declares identity replaces the inherited list', () {
      expect(ir.nodeFor(r'$RedeclaringIntent')!.identityFields, ['refreshKey']);
    });

    test('the root keeps its declared identity', () {
      expect(ir.nodeFor(r'$RootIntent')!.identityFields, ['target']);
    });

    test('no ancestor selection leaves the list empty', () {
      expect(ir.nodeFor(r'$UnscopedIntent')!.identityFields, isEmpty);
    });
  });
}
