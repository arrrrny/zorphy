// Paired test for lib/src/parser/hierarchy_resolver/node_reader.dart: a
// declaration's members are read once, here, into the IR every emitter
// consumes. The field metadata this file reads (wire name, redaction, the
// `@ZorphyMock` hint on either declaration form, a computed getter's
// exclusion) is asserted through the resolver's public entry point.
//
// zorphy#1073 wired the hint; zorphy#1076 is the follow-up that asks for its
// mirror. Both declaration forms matter: a getter on an abstract archetype and
// a real field (including a field-formal constructor parameter).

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

Future<PolymorphicIr> _resolve(String source) async {
  final root = Directory('test/.node_reader_1076_tmp').absolute.path;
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

ZorphyFieldIr _field(PolymorphicIr ir, String node, String name) =>
    ir.nodeFor(node)!.fields.singleWhere((field) => field.name == name);

void main() {
  group('field metadata', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

enum Status { idle, busy }

@ZorphyEntity(principalKey: #id)
abstract class \$Probe {
  String get id;

  @ZorphyField(wireName: 'identifier')
  String get key;

  @ZorphyRedacted()
  String get secret;

  @ZorphyMock(preset: 'email')
  String get email;

  @ZorphyMock(example: [7, 8])
  List<int> get numbers;

  List<Status> get statuses;
}
''',
      );
    });

    test('wire metadata is read from the getter', () {
      expect(_field(ir, r'$Probe', 'key').wireName, 'identifier');
    });

    test('redaction is read from the getter', () {
      expect(_field(ir, r'$Probe', 'secret').isRedacted, isTrue);
    });

    test('a @ZorphyMock preset is read from the getter', () {
      expect(_field(ir, r'$Probe', 'email').mockHint?.preset, 'email');
    });

    test('a @ZorphyMock example is lowered onto the field', () {
      expect(_field(ir, r'$Probe', 'numbers').mockHint?.example, [7, 8]);
    });

    test('the enum element type is recorded for a collection of enums', () {
      expect(_field(ir, r'$Probe', 'statuses').enumElementTypes, {'Status'});
    });

    test('an unannotated field carries no mock hint', () {
      expect(_field(ir, r'$Probe', 'id').mockHint, isNull);
    });
  });

  group('@ZorphyMock reaches the field IR (zorphy#1073)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$GetterDoc {
  @ZorphyMock(preset: 'email')
  String get email;

  String get plain;
}

@ZorphyValue()
class \$FieldDoc {
  @ZorphyMock(example: 7)
  final int count;

  const \$FieldDoc({this.count = 0});
}
''',
      );
    });

    test('a getter hint is carried', () {
      expect(_field(ir, r'$GetterDoc', 'email').mockHint!.preset, 'email');
    });

    test('an unannotated getter carries no hint', () {
      expect(_field(ir, r'$GetterDoc', 'plain').mockHint, isNull);
    });

    test('a field hint is carried', () {
      expect(_field(ir, r'$FieldDoc', 'count').mockHint!.example, 7);
    });
  });

  test(
    'a @ZorphyMock on the field behind a field-formal parameter is read',
    () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Seeded {
  @ZorphyMock(example: 3)
  final int count;

  const \$Seeded({required this.count});
}
''',
      );
      expect(_field(ir, r'$Seeded', 'count').mockHint?.example, 3);
    },
  );

  test(
    'a computed getter overriding an inherited one is not a payload field',
    () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Base {
  String get id;

  String? get documentId;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Probe implements \$Base {
  @override
  String? get documentId => null;
}
''',
      );
      final probe = ir.nodeFor(r'$Probe')!;
      expect(
        probe.fields.map((field) => field.name),
        isNot(contains('documentId')),
      );
      expect(probe.isComputedMember('documentId'), isTrue);
    },
  );

  test('a non-archetype interface is kept as written', () async {
    final ir = await _resolve(
      '$_annotationImport'
      '''
part 'nodes.zorphy.dart';

abstract interface class Marker {}

@ZorphyValue()
abstract class \$Tagged implements Marker {
  String get tag;
}
''',
    );
    expect(ir.nodeFor(r'$Tagged')!.declaredInterfaces, ['Marker']);
  });

  // Issue #1169: a NAMED constructor of a value spec is carried on the node,
  // with the pieces the analyzer element model does not expose (the
  // initializer list, the redirect target, the documentation) read from the
  // parsed AST. The mirror itself is the emitter's decision; this file pins
  // what the reader hands it.
  group('named constructors (issue #1169)', () {
    test('a value named constructor is carried with its parts', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

class Market {
  const Market();
}

const defaultMarket = Market();

@ZorphyValue()
abstract class \$Config {
  final Market market;
  final Uri? endpoint;

  const \$Config({this.market = defaultMarket, this.endpoint});

  /// A market-only config.
  const \$Config.mockFirst({this.market = defaultMarket})
      : endpoint = null;

  const factory \$Config.live(Uri endpoint) = \$Config;
}
''',
      );
      final named = ir.nodeFor(r'$Config')!.namedConstructors;
      expect(named.map((ctor) => ctor.name), ['mockFirst', 'live']);
      final mock = named.first;
      expect(mock.isFactory, isFalse);
      expect(mock.isConst, isTrue);
      expect(mock.initializers, ['endpoint = null']);
      expect(mock.redirectTarget, isNull);
      expect(mock.documentation, ['/// A market-only config.']);
      expect(mock.parameters.single.name, 'market');
      expect(
        mock.parameters.single.isFieldFormal,
        isTrue,
        reason: '`this.market` is a field formal; `required int seats` is not',
      );
      expect(mock.parameters.single.defaultValue, 'defaultMarket');
      final live = named.last;
      expect(live.isFactory, isTrue);
      expect(live.redirectTarget, r'$Config');
    });

    test('an entity carries none', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyEntity(principalKey: #id)
final class \$Row {
  final String id;

  const \$Row({required this.id});

  const \$Row.seeded() : id = 'x';
}
''',
      );
      expect(ir.nodeFor(r'$Row')!.namedConstructors, isEmpty);
    });

    test(
      'a constructor whose default names an own static is not carried',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Example {
  static const fallback = 'x';

  final String label;

  const \$Example({this.label = ''});

  const \$Example.named({this.label = fallback});
}
''',
        );
        expect(ir.nodeFor(r'$Example')!.namedConstructors, isEmpty);
      },
    );

    test('a constructor whose compound default names an own static is not '
        'carried', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Compound {
  static const fallback = 1;

  final List<int> items;

  const \$Compound({required this.items});

  const \$Compound.named({List<int> seed = const [fallback]})
      : items = seed;
}
''',
      );
      expect(
        ir.nodeFor(r'$Compound')!.namedConstructors,
        isEmpty,
        reason: 'the own static is nested inside a collection literal',
      );
    });

    test(
      'a constructor whose initializer names an own static is not carried',
      () async {
        final ir = await _resolve(
          '$_annotationImport'
          '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Seed {
  static const fallback = 'x';

  final String label;

  const \$Seed({required this.label});

  const \$Seed.named() : label = fallback;
}
''',
        );
        expect(
          ir.nodeFor(r'$Seed')!.namedConstructors,
          isEmpty,
          reason:
              'the parsed AST is unresolved, so the own static is matched '
              'by name',
        );
      },
    );

    test('copyWith preserves the list', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
final class \$Kept {
  final String id;

  const \$Kept({required this.id});

  const \$Kept.named(this.id);
}
''',
      );
      final node = ir.nodeFor(r'$Kept')!;
      final copied = node.copyWith(isUnion: true);
      expect(copied.namedConstructors, same(node.namedConstructors));
    });
  });

  group('intent identity reaches the node (zorphy#1273)', () {
    test('a declared identity is carried onto the node', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true, identity: [#target, #refreshKey])
abstract class \$ScopedIntent {
  String get target;
  String get refreshKey;
  String get requestSlots;
}
''',
      );

      expect(ir.nodeFor(r'$ScopedIntent')!.identityFields, [
        'target',
        'refreshKey',
      ]);
    });

    test('an intent with no identity carries the empty list', () async {
      final ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$PlainIntent {
  String get target;
}
''',
      );

      expect(ir.nodeFor(r'$PlainIntent')!.identityFields, isEmpty);
    });
  });
}
