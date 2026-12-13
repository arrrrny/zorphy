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
          '${_annotationImport}'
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

  group('arrrrny/zorphy#1082 — a renamed variant binds into its own scope', () {
    test('an inherited payload decodes as the leaf\'s type parameter', () async {
      // `Envelope<T> { T get payload }` under `Closed<U>`: the leaf redeclares
      // the field in its OWN scope (`final U payload`), so the codec composed
      // for Closed must speak `U` — the declaring node's `T` is not a type
      // there, and `_boundaryAs<T>` inside a method declaring `<U>` is an
      // `undefined_class` at analysis time.
      final out = await _compose(
        '$_annotationImport'
        r'''
part 'nodes.zorphy.dart';

@ZorphyUnion()
abstract class $Envelope<T> {
  T get payload;
}

@ZorphyValue()
abstract class $Closed<U> implements $Envelope<U> {}
''',
      );

      expect(out, contains('final class Closed<U> extends Envelope<U>'));
      // The codec composed for Closed speaks U in BOTH directions: a leftover
      // declaring-scope T would be an `undefined_class` inside `<U>`.
      expect(
        out,
        contains('static ZorphyBoundaryResult<Closed<U>> fromWire<U>('),
      );
      expect(out, contains('ZorphyBoundaryResult<U> Function('));
      expect(
        out,
        contains(
          'Map<String, Object?> Function(U value, {int depth, int maxDepth})? encodeT,',
        ),
      );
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
}
