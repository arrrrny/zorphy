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

  group('field-formal annotations across constructors (#1524 review)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        "import 'package:json_annotation/json_annotation.dart';\n"
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$AnnotatedFirst {
  final String password;
  final String nick;
  final bool active;

  \$AnnotatedFirst({
    @ZorphyRedacted() required this.password,
    @JsonKey(name: 'nick_name') required this.nick,
    @ZorphyDomainBool() required this.active,
  });
  \$AnnotatedFirst.plain(this.password, this.nick, this.active);
}

@ZorphyValue()
final class \$AnnotatedLast {
  final String password;
  final String nick;
  final bool active;

  \$AnnotatedLast.plain(this.password, this.nick, this.active);
  \$AnnotatedLast({
    @ZorphyRedacted() required this.password,
    @JsonKey(name: 'nick_name') required this.nick,
    @ZorphyDomainBool() required this.active,
  });
}
''',
      );
    });

    for (final node in [r'$AnnotatedFirst', r'$AnnotatedLast']) {
      test(
        '$node keeps redaction when an unannotated constructor also exists',
        () {
          expect(_field(ir, node, 'password').isRedacted, isTrue);
        },
      );

      test(
        '$node keeps @JsonKey wire name and @ZorphyDomainBool union-wise',
        () {
          expect(_field(ir, node, 'nick').wireName, 'nick_name');
          expect(_field(ir, node, 'active').isDomainBool, isTrue);
        },
      );
    }
  });

  group('field-formal enum fallback validation (#1524 review)', () {
    test(
      'an incompatible formal-parameter unknownEnumValue is diagnosed',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

enum Color { red }
enum Other { unknown }

@ZorphyValue()
final class \$Mismatched {
  final Color color;

  \$Mismatched({@ZorphyField(unknownEnumValue: Other.unknown) this.color});
}
''',
        );
        expect(
          ir.diagnostics.map((d) => d.code),
          contains(ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch),
        );
      },
    );

    test(
      'a compatible formal-parameter unknownEnumValue is accepted',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

enum Color { red, unknown }

@ZorphyValue()
final class \$Matched {
  final Color color;

  \$Matched({@ZorphyField(unknownEnumValue: Color.unknown) this.color});
}
''',
        );
        expect(
          ir.diagnostics.map((d) => d.code),
          isNot(contains(ZorphyDiagnosticCode.e012UnknownEnumTypeMismatch)),
        );
        expect(
          _field(ir, r'$Matched', 'color').unknownEnumValue,
          'Color.unknown',
        );
      },
    );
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

class \$Other {
  static const int tag = 1;
}

@ZorphyValue()
final class \$Probe extends Base {
  static const int fallback = 7;

  final int id;
  final String secret;

  const \$Probe({required this.id, required this.secret});

  /// Kept.
  const \$Probe.kept(this.id, this.secret);

  const \$Probe.withInit() : id = 0, secret = 'w';

  const \$Probe.ownStatic({int n = fallback}) : id = n, secret = 'o';

  const \$Probe.archetypeDefault({int n = \$Other.tag})
      : id = n,
        secret = 'd';

  const \$Probe.archetypeInit() : id = \$Other.tag, secret = 'i';

  const \$Probe.mentionsSpec() : id = 0, secret = \$Probe;

  const \$Probe.mentionsGenerated() : id = 0, secret = Probe;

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

    test('only the reproducible constructors are carried', () {
      final named = ir.nodeFor(r'$Probe')!.namedConstructors;
      expect(named.map((ctor) => ctor.name), ['kept', 'withInit']);
      expect(named.first.documentation, ['/// Kept.']);
      expect(named.last.initializers, ['id = 0', "secret = 'w'"]);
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
        // Imported with a prefix ONLY: the spec and its wire interface are
        // reachable as `p.Fee` / `p.FeeGraphqlWire`, never bare.
        'prefixed.dart':
            '''
$_annotationImport
part 'prefixed.zorphy.dart';

@ZorphyUnion()
abstract class \$Fee implements FeeGraphqlWire {
  factory \$Fee.flat(int amount) = \$FeeFlat;
}

class \$FeeFlat implements \$Fee, FeeGraphqlWire {
  final int amount;
  const \$FeeFlat(this.amount);

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      {'amount': amount};
}

abstract interface class FeeGraphqlWire {
  static ZorphyBoundaryResult<FeeGraphqlWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}
''',
        // The wire interface is hidden while the root and its spec stay
        // visible: recording it would emit a name the part cannot compile.
        'hidden.dart':
            '''
$_annotationImport
part 'hidden.zorphy.dart';

@ZorphyUnion()
abstract class \$Hidden implements HiddenGraphqlWire {
  factory \$Hidden.zero() = \$HiddenZero;
}

class \$HiddenZero implements \$Hidden, HiddenGraphqlWire {
  const \$HiddenZero();

  @override
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) => {};
}

abstract interface class HiddenGraphqlWire {
  static ZorphyBoundaryResult<HiddenGraphqlWire> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();

  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64});
}
''',
        'nodes.dart':
            '''
$_annotationImport
import 'barrel.dart';
import 'hidden.dart' hide HiddenGraphqlWire;
import 'prefixed.dart' as p;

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
  p.Fee get fee;
  Hidden get hidden;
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

    test('a prefixed root resolves through its prefix', () {
      final fee = _field(ir, r'$Doc', 'fee');
      expect(fee.wireInterfaceCodecs, <String, String>{
        'p.Fee': 'p.FeeGraphqlWire',
      });
      expect(fee.wireElementTypes, contains('p.Fee'));
    });

    test('a hidden interface keeps the native fallback', () {
      final hidden = _field(ir, r'$Doc', 'hidden');
      // The adapter interface is hidden, so it is never recorded as a codec:
      // the root decodes through its own native `fromWire`.
      expect(hidden.wireInterfaceCodecs, isEmpty);
      // The union root itself is still a nested wire node (#1272 recovers it
      // from the spec the source library declares), which is what makes the
      // codec call that native fallback instead of preserving a raw object.
      expect(hidden.wireElementTypes, contains('Hidden'));
    });
  });

  group('@ZorphyField wire options (issue #1275)', () {
    test(
      'includeIfNull and unknownEnumValue are lowered into the IR',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

enum ProbeTier { free, unknown }

@ZorphyValue()
abstract class \$Record {
  @ZorphyField(includeIfNull: false)
  String? get note;
  @ZorphyField(unknownEnumValue: ProbeTier.unknown)
  ProbeTier get tier;
}
''',
        );
        expect(_field(ir, r'$Record', 'note').includeIfNull, isFalse);
        expect(
          _field(ir, r'$Record', 'tier').unknownEnumValue,
          'ProbeTier.unknown',
        );
      },
    );
  });

  group(
    '@ZorphyField(includeInDigest:) on either declaration form (zorphy#1273)',
    () {
      late PolymorphicIr ir;

      setUpAll(() async {
        ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$DigestDoc {
  @ZorphyField(includeInDigest: false)
  String get listed;

  String get plain;
}

@ZorphyValue()
final class \$DigestSeed {
  @ZorphyField(includeInDigest: false)
  final String hidden = '';

  final String plain = '';

  const \$DigestSeed({required this.plain});
}
''',
        );
      });

      test('a getter annotation excludes the field', () {
        expect(_field(ir, r'$DigestDoc', 'listed').includeInDigest, isFalse);
        expect(_field(ir, r'$DigestDoc', 'plain').includeInDigest, isTrue);
      });

      test('a field annotation excludes the field behind its getter', () {
        // The getter is unannotated (true), the real field says false: the
        // pair is ANDed, so the field is excluded.
        expect(_field(ir, r'$DigestSeed', 'hidden').includeInDigest, isFalse);
        expect(_field(ir, r'$DigestSeed', 'plain').includeInDigest, isTrue);
      });
    },
  );
}
