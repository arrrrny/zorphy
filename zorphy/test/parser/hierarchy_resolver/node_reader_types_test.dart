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

  // arrrrny/zorphy#1277: the field may name the `$` spec while the wire
  // contract lives on the generated class beside it. The codec classifies a
  // field by the CLEAN name, so the generated class's name is what must be
  // recorded.
  test('a \$ spec records its generated wire class by clean name', () async {
    final ir = await _resolve({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Imported {
  String get note;
}

final class Imported implements \$Imported {
  @override
  final String note;
  Imported({required this.note});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'note': note};
  static ZorphyBoundaryResult<Imported> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  \$Imported get data;
}
''',
    });

    final field = ir
        .nodeFor(r'$ProbeIntent')!
        .fields
        .singleWhere((field) => field.name == 'data');
    expect(field.wireElementTypes, <String>{'Imported'});
  });

  // arrrrny/zorphy#1277: in a real build the sibling's generated part is a
  // same-phase output the analyzer cannot read, so the session sees the spec
  // alone. The codec still addresses its class by clean name, which the part
  // declares once the build writes it (#1257 has the same shape).
  test(
    'a \$ spec whose generated part is unreadable records its clean name',
    () async {
      final ir = await _resolve({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$Imported {
  String get note;
}
''',
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  \$Imported get data;
}
''',
      });

      final field = ir
          .nodeFor(r'$ProbeIntent')!
          .fields
          .singleWhere((field) => field.name == 'data');
      expect(field.wireElementTypes, <String>{'Imported'});
    },
  );
}
