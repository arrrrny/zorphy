// Paired test for lib/src/parser/hierarchy_resolver/node_reader_types.dart:
// the interface-clause and type-argument readings the node readers consume.
//
// Two behaviours of that part are pinned through the resolver's public entry
// point: the author's spelling of a prefixed interface survives (the analyzer
// reports the bare name), and a nested type declaring the Zorphy wire contract
// is recorded by name so the boundary codec can decode it through its own
// codec (arrrrny/zorphy#1035).
//
// zorphy#1114 narrowed this file's `on Object` catch around the analyzer
// session read to the expected `AnalysisException`, so an analyzer-API break
// propagates instead of being masked.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

Future<PolymorphicIr> _resolve(Map<String, String> files) async {
  final root = Directory('test/.issue_1114_types_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in files.entries) {
    File('${fixture.path}/${entry.key}')
      ..createSync(recursive: true)
      ..writeAsStringSync(entry.value);
  }
  final path = '${fixture.path}/probe.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

void main() {
  test('a prefixed interface keeps the author spelling', () async {
    final ir = await _resolve({
      'contract.dart': 'abstract class Contract {}',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart' as c;

part 'probe.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$Probe implements c.Contract {
  String get id;
}
''',
    });

    expect(ir.nodeFor(r'$Probe')!.declaredInterfaces, <String>['c.Contract']);
  });

  test('a nested wire type is recorded by name', () async {
    final ir = await _resolve({
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

class Wire {
  static ZorphyBoundaryResult<Wire> fromWire(Object? json) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  List<Wire> get wires;
}
''',
    });

    final field = ir
        .nodeFor(r'$Holder')!
        .fields
        .singleWhere((field) => field.name == 'wires');
    expect(field.wireElementTypes, <String>{'Wire'});
    expect(field.wireInterfaceCodecs, isEmpty);
  });

  test(
    'a type delegating its wire contract to an interface records it',
    () async {
      final ir = await _resolve({
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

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
      });

      final field = ir
          .nodeFor(r'$Holder')!
          .fields
          .singleWhere((field) => field.name == 'root');
      expect(field.wireElementTypes, <String>{'Root'});
      expect(field.wireInterfaceCodecs, <String, String>{'Root': 'Adapter'});
    },
  );

  test('two candidate interfaces are ambiguous and record nothing', () async {
    final ir = await _resolve({
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class First {
  static ZorphyBoundaryResult<First> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

abstract interface class Second {
  static ZorphyBoundaryResult<Second> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

class Root implements First, Second {
  static ZorphyBoundaryResult<Root> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  Root get root;
}
''',
    });

    final field = ir
        .nodeFor(r'$Holder')!
        .fields
        .singleWhere((field) => field.name == 'root');
    expect(field.wireElementTypes, <String>{'Root'});
    expect(field.wireInterfaceCodecs, isEmpty);
  });

  test(
    'an interface whose fromWire cannot serve both call sites is not recorded',
    () async {
      final ir = await _resolve({
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class Adapter {
  static ZorphyBoundaryResult<Adapter> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

class Root implements Adapter {
  static ZorphyBoundaryResult<Root> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  Root get root;
}
''',
      });

      final field = ir
          .nodeFor(r'$Holder')!
          .fields
          .singleWhere((field) => field.name == 'root');
      expect(field.wireElementTypes, <String>{'Root'});
      expect(
        field.wireInterfaceCodecs,
        isEmpty,
        reason:
            'the boundary call passes mode/depth/maxDepth and the patch '
            'call passes none, so a minimal fromWire cannot serve both',
      );
    },
  );

  test(
    'an interface with a required named parameter is not recorded',
    () async {
      final ir = await _resolve({
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class Adapter {
  static ZorphyBoundaryResult<Adapter> fromWire(
    Map<String, Object?> raw, {
    required ZorphyWireMode mode,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

class Root implements Adapter {
  static ZorphyBoundaryResult<Root> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  Root get root;
}
''',
      });

      final field = ir
          .nodeFor(r'$Holder')!
          .fields
          .singleWhere((field) => field.name == 'root');
      expect(
        field.wireInterfaceCodecs,
        isEmpty,
        reason: 'the patch envelope calls fromWire(map) with no named args',
      );
    },
  );

  test('an interface whose fromWire takes a String is not recorded', () async {
    final ir = await _resolve({
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class Adapter {
  static ZorphyBoundaryResult<Adapter> fromWire(
    String raw, {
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
    });

    final field = ir
        .nodeFor(r'$Holder')!
        .fields
        .singleWhere((field) => field.name == 'root');
    expect(field.wireElementTypes, <String>{'Root'});
    expect(
      field.wireInterfaceCodecs,
      isEmpty,
      reason:
          'the decoder passes a Map<String, Object?> where the interface '
          'requires a String, so the emitted call would not compile',
    );
  });

  test(
    'a foreign type named ZorphyBoundaryResult is not a wire type',
    () async {
      final ir = await _resolve({
        'foreign.dart': '''
class ZorphyBoundaryResult<T> {
  const ZorphyBoundaryResult();
}
''',
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'foreign.dart' as f;

part 'probe.zorphy.dart';

class Wire {
  static f.ZorphyBoundaryResult<Wire> fromWire(Object? json) =>
      f.ZorphyBoundaryResult<Wire>();
}

@ZorphyValue()
abstract class \$Holder {
  Wire get wire;
}
''',
      });

      final field = ir
          .nodeFor(r'$Holder')!
          .fields
          .singleWhere((field) => field.name == 'wire');
      expect(
        field.wireElementTypes,
        isEmpty,
        reason: 'the wire contract is identified by library and type, not name',
      );
    },
  );

  test('two interfaces rendering to the same name are ambiguous', () async {
    const adapter = '''
abstract interface class Foo {
  static ZorphyBoundaryResult<Foo> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''';
    final ir = await _resolve({
      'a.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n$adapter",
      'b.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n$adapter",
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'a.dart' as a;
import 'b.dart' as b;

part 'probe.zorphy.dart';

class Root implements a.Foo, b.Foo {
  static ZorphyBoundaryResult<Root> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class \$Holder {
  Root get root;
}
''',
    });

    final field = ir
        .nodeFor(r'$Holder')!
        .fields
        .singleWhere((field) => field.name == 'root');
    expect(
      field.wireInterfaceCodecs,
      isEmpty,
      reason:
          'a.Foo and b.Foo both render as Foo, but they are two '
          'candidates: the choice would be arbitrary',
    );
  });

  group('wire contract edge cases (surviving mutants)', () {
    test('an unresolved nullable archetype keeps its source ? and a plain '
        'non-nullable field does not', () async {
      // The #1013 shape: a field written `RetryStrategy?` where
      // `RetryStrategy` is a not-yet-generated archetype resolves to an
      // invalid type whose nullability suffix is `none`, so the nullability
      // must be recovered from the source text (a `?`), while a plain
      // non-nullable field must not be mistaken for nullable.
      final ir = await _resolve({
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class \$RetryStrategy {
  int get attempts;
}

@ZorphyValue()
abstract class \$ClientConfig {
    // Body-less payload getter (a body-carrying getter is COMPUTED now — #1452 —
    // so the nullable field under test must be a genuine payload member).
    RetryStrategy? get retry;
    String get host;
  }
''',
      });

      final config = ir.nodeFor(r'$ClientConfig')!;
      final retry = config.fields.singleWhere((f) => f.name == 'retry');
      expect(retry.type, 'RetryStrategy');
      expect(
        retry.isNullable,
        isTrue,
        reason: 'the source ? wins over the unresolved suffix none',
      );
      final host = config.fields.singleWhere((f) => f.name == 'host');
      expect(
        host.isNullable,
        isFalse,
        reason: 'a plain non-nullable field stays non-nullable',
      );
    });

    test(
      'an interface with a non-static fromWire is not a wire element',
      () async {
        final ir = await _resolve({
          'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class Adapter {
  ZorphyBoundaryResult<Adapter> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  });
}

@ZorphyValue()
abstract class \$Holder {
  Adapter get a;
}
''',
        });

        final field = ir
            .nodeFor(r'$Holder')!
            .fields
            .singleWhere((field) => field.name == 'a');
        expect(
          field.wireElementTypes,
          isEmpty,
          reason: 'a non-static fromWire does not declare the wire contract',
        );
      },
    );

    test('a static helper that is not fromWire does not satisfy the recursion '
        'policy', () async {
      final ir = await _resolve({
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class Adapter {
  static String parse(Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => '';

  static ZorphyBoundaryResult<Adapter> fromWire(
    String raw, {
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
  Root get r;
}
''',
      });

      final field = ir
          .nodeFor(r'$Holder')!
          .fields
          .singleWhere((field) => field.name == 'r');
      expect(
        field.wireInterfaceCodecs,
        isEmpty,
        reason:
            'the fromWire has a String positional and fails the policy, so '
            'Adapter is not a codec; a same-shaped helper with another name '
            'must not stand in for it',
      );
    });

    test('nested and prefixed generics keep their written type tree', () async {
      // Exercises _writtenTypeTree on nested, nullable and prefixed generics:
      // every level keeps the spelling the source wrote, which the generated
      // part resolves against this library's imports.
      final ir = await _resolve({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

class Wire<T> {
  static ZorphyBoundaryResult<Wire<T>> fromWire<T>(Map<String, Object?> raw) =>
      throw UnimplementedError();
}
''',
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart' as p;

part 'probe.zorphy.dart';

@ZorphyValue()
abstract class \$Holder {
  Map<String, List<int?>> get m;
  p.Wire<int> get pw;
  List<Map<String, Object?>?> get n;
  List<Wire<int>?> get lw;
}
''',
      });

      final fields = {
        for (final f in ir.nodeFor(r'$Holder')!.fields) f.name: f,
      };
      expect(fields['m']!.type, 'Map<String, List<int?>>');
      expect(fields['pw']!.type, 'p.Wire<int>');
      expect(fields['n']!.type, 'List<Map<String, Object?>?>');
      expect(fields['lw']!.type, 'List<Wire<int>?>');
    });
  });
}
