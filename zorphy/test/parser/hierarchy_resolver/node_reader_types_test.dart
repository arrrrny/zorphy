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
}
