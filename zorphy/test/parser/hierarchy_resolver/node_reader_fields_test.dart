// Paired test for lib/src/parser/hierarchy_resolver/node_reader_fields.dart:
// the constructor-sourced field metadata (field-formal defaults, a redacted
// field-formal parameter, the leaf's static-member names) and the named
// constructor reader's fail-closed refusals. Asserted through the resolver's
// public entry point, like node_reader_test.dart.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

Future<PolymorphicIr> _resolve(String source) =>
    _resolveFiles({'nodes.dart': source}, 'nodes.dart');

/// Resolves [entry] with every file in [files] written beside it, so a fixture
/// can span libraries the way a real package does.
Future<PolymorphicIr> _resolveFiles(
  Map<String, String> files,
  String entry,
) async {
  final root = Directory('test/.node_reader_fields_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
  });
  for (final file in files.entries) {
    File('${fixture.path}/${file.key}').writeAsStringSync(file.value);
  }
  final path = '${fixture.path}/$entry';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

ZorphyFieldIr _field(PolymorphicIr ir, String node, String name) =>
    ir.nodeFor(node)!.fields.singleWhere((field) => field.name == name);

void main() {
  group('constructor-sourced field metadata', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Seeded {
  static const fallback = 7;

  final int id;
  final String secret;

  const \$Seeded({required this.id, @ZorphyRedacted() this.secret = 'x'});
}
''',
      );
    });

    test('a field-formal default is recorded on the field', () {
      expect(_field(ir, r'$Seeded', 'secret').constructorDefault, "'x'");
      expect(_field(ir, r'$Seeded', 'id').constructorDefault, isNull);
    });

    test(
      '@ZorphyRedacted on the parameter redacts the field it initializes',
      () {
        expect(_field(ir, r'$Seeded', 'secret').isRedacted, isTrue);
        expect(_field(ir, r'$Seeded', 'id').isRedacted, isFalse);
      },
    );

    test("the leaf's static members are recorded on every field", () {
      expect(_field(ir, r'$Seeded', 'id').staticMemberNames, {'fallback'});
    });
  });

  group('named constructors the parsed AST cannot port', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

class Base {
  const Base({int n = 0});
}

@ZorphyValue()
final class \$Probe extends Base {
  final int id;
  final String secret;

  const \$Probe({required this.id, required this.secret});

  /// Kept.
  const \$Probe.kept(this.id, this.secret);

  const \$Probe.superFormal({
    required this.id,
    required this.secret,
    super.n,
  });

  const \$Probe.superInit({required this.id, required this.secret})
      : super(n: 1);

  factory \$Probe.bodyy(int id) {
    return \$Probe(id: id, secret: 'y');
  }

  const \$Probe.fromTrusted() : id = 0, secret = 'z';

  const \$Probe.generative() : this(id: 0, secret: 'g');
}
''',
      );
    });

    test('only the reproducible constructor is carried', () {
      final named = ir.nodeFor(r'$Probe')!.namedConstructors;
      expect(named.map((ctor) => ctor.name), ['kept']);
      expect(named.single.documentation, ['/// Kept.']);
    });
  });

  group('wire interface codecs', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

abstract interface class Adapter {
  static ZorphyBoundaryResult<Adapter> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

class Root implements Adapter {
  static ZorphyBoundaryResult<Root> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  Root get root;
}
''',
      );
    });

    test('the interface codec of a delegated wire type is recorded', () {
      expect(
        _field(ir, r'$Holder', 'root').wireInterfaceCodecs,
        <String, String>{'Root': 'Adapter'},
      );
    });
  });

  group('wire interface codecs of an imported generated root', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolveFiles({
        // The generated part is deliberately absent: in a real build it is an
        // output of the same phase, unreadable while `nodes.dart` resolves
        // (arrrrny/zorphy#1257).
        'union.dart':
            '''
$_annotationImport
part 'union.zorphy.dart';

@ZorphyUnion()
abstract class \$Price implements PriceGraphqlWire {
  factory \$Price.range(int min, int max) = \$PriceRange;
  factory \$Price.single(int amount) = \$PriceSingle;
}

class \$PriceRange implements \$Price, PriceGraphqlWire {
  final int min;
  final int max;
  const \$PriceRange(this.min, this.max);

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'min': min, 'max': max};
}

class \$PriceSingle implements \$Price, PriceGraphqlWire {
  final int amount;
  const \$PriceSingle(this.amount);

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'amount': amount};
}

abstract interface class PriceGraphqlWire {
  static ZorphyBoundaryResult<PriceGraphqlWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}

@ZorphyValue()
abstract class \$Ambiguous implements FirstWire, SecondWire {}

abstract interface class FirstWire {
  static ZorphyBoundaryResult<FirstWire> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

abstract interface class SecondWire {
  static ZorphyBoundaryResult<SecondWire> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Plain {}

@ZorphyValue()
abstract class \$Shadow implements ShadowSpecWire {}

abstract interface class ShadowSpecWire {
  static ZorphyBoundaryResult<ShadowSpecWire> fromWire(
    Map<String, Object?> raw,
  ) => throw UnimplementedError();
}
''',
        'barrel.dart': "export 'union.dart';\n",
        'nodes.dart':
            '''
$_annotationImport
import 'barrel.dart';

part 'nodes.zorphy.dart';

abstract interface class LocalWire {
  static ZorphyBoundaryResult<LocalWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}

class Shadow implements LocalWire {
  static ZorphyBoundaryResult<Shadow> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {};
}

@ZorphyEntity(principalKey: #id)
abstract class \$Doc {
  String get id;
  Price get price;
  Ambiguous get ambiguous;
  Plain get plain;
  Missing get missing;
  Shadow get shadow;
}
''',
      }, 'nodes.dart');
    });

    test('the root is recovered from the spec the source library declares', () {
      final price = _field(ir, r'$Doc', 'price');
      expect(price.wireInterfaceCodecs, <String, String>{
        'Price': 'PriceGraphqlWire',
      });
      expect(price.wireElementTypes, contains('Price'));
    });

    test('a spec with two candidate interfaces records nothing', () {
      expect(_field(ir, r'$Doc', 'ambiguous').wireInterfaceCodecs, isEmpty);
    });

    test('a spec with no wire interface records nothing', () {
      expect(_field(ir, r'$Doc', 'plain').wireInterfaceCodecs, isEmpty);
    });

    test('a type with no spec records nothing', () {
      expect(_field(ir, r'$Doc', 'missing').wireInterfaceCodecs, isEmpty);
    });

    test('a resolved type keeps its own interface over its spec', () {
      expect(
        _field(ir, r'$Doc', 'shadow').wireInterfaceCodecs,
        <String, String>{'Shadow': 'LocalWire'},
      );
    });
  });
}
