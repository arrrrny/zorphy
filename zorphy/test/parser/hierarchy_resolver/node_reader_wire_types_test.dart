// Paired test for lib/src/parser/hierarchy_resolver/node_reader_wire_types.dart:
// the wire element names the boundary codec classifies a field by.
//
// Both behaviours are pinned through the resolver's public entry point
// (arrrrny/zorphy#1277): a field may name the `$` spec while the wire contract
// lives on the generated class beside it, and a sibling's generated part is a
// same-phase output the session cannot read, so the clean name is recorded
// from the spec alone (#1257 has the same shape).

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

Future<PolymorphicIr> _resolve(Map<String, String> files) async {
  final root = Directory('test/.issue_1277_wire_types_tmp').absolute.path;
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

part 'contract.zorphy.dart';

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

  // arrrrny/zorphy#1277 review: an absent clean-name class only signals a
  // same-phase output when the library declares the generated part. With no
  // part directive nothing will ever declare the wire contract, so the codec
  // must not classify the field as a nested node.
  test('a \$ spec with no declared generated part records nothing', () async {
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
    expect(field.wireElementTypes, isEmpty);
  });

  // arrrrny/zorphy#1277: the `$` spec may be imported under a prefix. The
  // qualifier is a namespace, not a type name, so the codec must still resolve
  // the spec through it and address the generated class by its clean name.
  test('a prefixed \$ spec records its generated wire class', () async {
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
import 'contract.dart' as p;

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  p.\$Imported get data;
}
''',
    });

    final field = ir
        .nodeFor(r'$ProbeIntent')!
        .fields
        .singleWhere((field) => field.name == 'data');
    expect(
      field.wireElementTypes,
      <String>{'p.Imported'},
      reason:
          'the prefix is a namespace, so the recorded text keeps the '
          'qualifier the source wrote',
    );
  });

  // arrrrny/zorphy#1357: the value-only spec helpers record a `$` spec's clean
  // wire class for a VALUE, but not for an ENTITY — a field spelled with a
  // foreign entity's `$` spec was classified as a scalar and emitted a plain
  // `_boundaryAs` cast that rejects the wire map (the fetch checkpoint's
  // foreign `$ScrapeTarget` field). The entity spec must resolve to its clean
  // generated class and record that name.
  test('a \$ spec of a foreign ENTITY records its clean wire class', () async {
    final ir = await _resolve({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$ForeignEnt {
  String get id;
}

final class ForeignEnt implements \$ForeignEnt {
  @override
  final String id;
  const ForeignEnt(this.id);
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'id': id};
  static ZorphyBoundaryResult<ForeignEnt> fromWire(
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

@ZorphyEntity(principalKey: #rootKey)
abstract class \$WalletRoot {
  String get rootKey;
}

@ZorphyEntity(principalKey: #rootKey)
abstract class \$WalletLeaf implements \$WalletRoot {
  @override
  String get rootKey;
  \$ForeignEnt get target;
}
''',
    });

    final field = ir
        .nodeFor(r'$WalletLeaf')!
        .fields
        .singleWhere((field) => field.name == 'target');
    expect(
      field.wireElementTypes,
      <String>{'ForeignEnt'},
      reason:
          'a \$ spec of a foreign entity records the clean generated class so '
          'the boundary codec decodes it through fromWire, not a plain cast',
    );
  });

  // arrrrny/zorphy#1357 review: the same-phase entity branch of
  // `_entitySamePhaseWireName` (node_reader_wire_types.dart:77-89) had no
  // coverage — the only entity case declared its clean class, so it reached
  // `_generatedWireClass` only. These three cases pin that branch's
  // fail-closed contract: an entity spec with an absent clean class and a
  // declared generated part records its clean name; a generic entity spec
  // records nothing; an entity spec with no declared generated part records
  // nothing. The first is red without the fix (the value-only helpers miss
  // an entity spec); the latter two keep the refusal if the guards regress.
  test('a \$ entity spec with an absent clean class and a declared part records its clean name', () async {
    final ir = await _resolve({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$EntA {
  String get id;
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  \$EntA get data;
}
''',
    });

    final field = ir
        .nodeFor(r'$ProbeIntent')!
        .fields
        .singleWhere((field) => field.name == 'data');
    expect(
      field.wireElementTypes,
      <String>{'EntA'},
      reason:
          'an entity spec with an absent clean class and a declared generated '
          'part records its clean name so the boundary codec decodes it '
          'through fromWire',
    );
  });

  test('a generic \$ entity spec records nothing', () async {
    final ir = await _resolve({
      'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$GenEnt<T> {
  T get value;
}
''',
      'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  \$GenEnt<String> get data;
}
''',
    });

    final field = ir
        .nodeFor(r'$ProbeIntent')!
        .fields
        .singleWhere((field) => field.name == 'data');
    expect(
      field.wireElementTypes,
      isEmpty,
      reason:
          'a generic entity spec has no addressable codec, so the '
          'same-phase branch refuses (fail closed)',
    );
  });

  test(
    'a \$ entity spec with no declared generated part records nothing',
    () async {
      final ir = await _resolve({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyEntity(principalKey: #id)
abstract class \$EntC {
  String get id;
}
''',
        'probe.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ProbeIntent {
  \$EntC get data;
}
''',
      });

      final field = ir
          .nodeFor(r'$ProbeIntent')!
          .fields
          .singleWhere((field) => field.name == 'data');
      expect(
        field.wireElementTypes,
        isEmpty,
        reason:
            'an entity spec with no declared generated part has no wire '
            'class to address, so the same-phase branch refuses (fail closed)',
      );
    },
  );
}
