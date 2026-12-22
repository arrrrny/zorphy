// Paired test for lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart:
// the intent payload encodability verdict and the type predicates behind it.
//
// The diagnostic-location lookup (`_nameLocation`) this file used to pin moved
// to resolve_phases.dart in the #1026 module split, so its assertion moved to
// resolve_phases_test.dart with it. zorphy#1114 narrowed this file's `on Object`
// catch around the analyzer session read to the expected `AnalysisException`,
// so an analyzer-API break propagates instead of being masked.

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

Future<PolymorphicIr> _resolve(
  String source, {
  Map<String, String> extraFiles = const {},
}) async {
  final root = Directory('test/.issue_1114_helpers_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  final path = '${fixture.path}/probe.dart';
  File(path).writeAsStringSync(source);
  for (final entry in extraFiles.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection.contextFor(path).currentSession.getResolvedLibrary(path)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  await collection.dispose();
  return ir;
}

void main() {
  test('an intent payload keeps only canonical command forms', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class \$TickIntent {
  String get id;
  DateTime get at;
  Duration get every;
}
''');

    final message = ir.diagnostics
        .firstWhere(
          (diagnostic) =>
              diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
        )
        .message;
    expect(message, contains('"every"'));
    expect(message, isNot(contains('"at"')));
  });

  // The interface rule [_singleWireInterface] owns: an explicit interface
  // contract is preferred over the type's own codec, and two candidates are
  // ambiguous, so neither is recorded (arrrrny/zorphy#1238, #1257).
  test('a wire type with two candidate interfaces records no codec', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

abstract interface class First {
  static ZorphyBoundaryResult<First> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

abstract interface class Second {
  static ZorphyBoundaryResult<Second> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

class Both implements First, Second {
  static ZorphyBoundaryResult<Both> fromWire(Map<String, Object?> raw) =>
      throw UnimplementedError();
}

@ZorphyValue()
abstract class Probe {
  Both get both;
}
''');

    final both = ir
        .nodeFor('Probe')!
        .fields
        .singleWhere((field) => field.name == 'both');
    expect(both.wireInterfaceCodecs, isEmpty);
  });

  // arrrrny/zorphy#1272: the resolver's dynamic verdict must agree with
  // `hasCanonicalJsonForm` (#1024), which rejects dynamic everywhere.
  test('dynamic is not a canonical intent payload in any position', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class \$BlobIntent {
  dynamic get blob;
  List<dynamic> get many;
  Map<String, dynamic> get valued;
  Map<dynamic, String> get keyed;
}
''');

    final rejected = {
      for (final diagnostic in ir.diagnostics)
        if (diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable)
          RegExp(r'intent field "([^"]+)"')
              .firstMatch(diagnostic.message)
              ?.group(1),
    };
    expect(rejected, {'blob', 'many', 'valued', 'keyed'});
  });

  // arrrrny/zorphy#1272: a `@ZorphyValue` declared in ANOTHER library is the
  // same canonical command payload a local one is.
  test('an imported @ZorphyValue is a canonical intent payload', () async {
    final ir = await _resolve(
      '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class \$CarryIntent {
  \$SellerKey get key;
  \$SellerKey? get maybeKey;
  List<\$SellerKey> get keys;
}
''',
      extraFiles: {
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyValue()
abstract class \$SellerKey {
  String get id;
}
''',
      },
    );

    expect(
      ir.diagnostics.where(
        (d) => d.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
      ),
      isEmpty,
    );
  });

  test('a cyclic imported @ZorphyValue terminates', () async {
    final ir = await _resolve(
      '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent()
abstract class \$CarryIntent {
  \$A get a;
}
''',
      extraFiles: {
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyValue()
abstract class \$A {
  String get name;
  \$B? get b;
}

@ZorphyValue()
abstract class \$B {
  \$A? get a;
}
''',
      },
    );

    expect(
      ir.diagnostics.where(
        (d) => d.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
      ),
      isEmpty,
    );
  });

  // arrrrny/zorphy#1272: a union root is only as encodable as its variants,
  // because the root's `toWire` dispatches to whichever variant it holds.
  test('a union variant with an unencodable field is rejected', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion()
abstract class \$Temporal {
  factory \$Temporal.idle() = \$IdleTemporal;
}

class \$IdleTemporal implements \$Temporal {
  Duration get wait;
}

@ZorphyIntent()
abstract class \$CarryIntent {
  \$Temporal get when;
}
''');

    final messages = ir.diagnostics
        .where((d) => d.code == ZorphyDiagnosticCode.e004FieldNotEncodable)
        .map((d) => d.message);
    expect(
      messages,
      anyElement(contains('"when"')),
      reason: 'the variant Duration makes the union payload non-canonical',
    );
  });
}
