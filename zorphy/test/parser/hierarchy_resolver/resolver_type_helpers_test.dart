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

Future<PolymorphicIr> _resolve(String source) =>
    _resolveFiles({'probe.dart': source}, entry: 'probe.dart');

/// Resolves [sources] as one analyzer context and reads [entry].
Future<PolymorphicIr> _resolveFiles(
  Map<String, String> sources, {
  String entry = 'intents.dart',
}) async {
  final root = Directory('test/.issue_1114_helpers_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    if (fixture.existsSync()) fixture.deleteSync(recursive: true);
    final rootDir = Directory(root);
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final file in sources.entries) {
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

  // #1287 review: the resolver must reach the same verdict as
  // `canonical_json.dart` for the top type and for written map arguments.
  test('the top type and map arguments agree with canonical_json', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$TopIntent {
  Object get plain;
  Object? get maybe;
  Null get nothing;
  List<Object?> get list;
  Map<String, Object?> get map;
}
''');

    expect(
      {
        for (final field in ir.rootFor('TopIntent')!.fields)
          field.name: field.hasCanonicalCommandForm,
      },
      {
        // `Object`/`Object?` is the JSON value type only in a value position;
        // `Null` has no canonical form anywhere.
        'plain': false,
        'maybe': false,
        'nothing': false,
        'list': true,
        'map': true,
      },
    );
  });

  test('a raw collection stays rejected, matching canonical_json', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: true)
abstract class \$RawIntent {
  List get rawList;
  Map get rawMap;
  Iterable get rawIterable;
}
''');

    expect(
      {
        for (final field in ir.rootFor('RawIntent')!.fields)
          field.name: field.hasCanonicalCommandForm,
      },
      {'rawList': false, 'rawMap': false, 'rawIterable': false},
    );
  });

  // #1287 review: a resolved type imported only under a prefix must keep the
  // source-written spelling in the field IR and in the wire metadata, because
  // the generated part resolves names against the declaration library's
  // imports.
  test('a prefix-only payload keeps its written spelling', () async {
    final ir = await _resolveFiles({
      'contract.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          '@ZorphyValue()\n'
          'abstract class CommandData {\n'
          '  static ZorphyBoundaryResult<CommandData> fromWire(\n'
          '    Map<String, Object?> raw,\n'
          '  ) => throw UnimplementedError();\n'
          '  String get note;\n'
          '}\n',
      'intents.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "import 'contract.dart' as p;\n"
          "part 'intents.zorphy.dart';\n"
          '@ZorphyIntent(replaySafe: true)\n'
          'abstract class \$Cmd {\n'
          '  p.CommandData get target;\n'
          '  List<p.CommandData> get targets;\n'
          '}\n',
    });

    final fields = {
      for (final field in ir.rootFor('Cmd')!.fields) field.name: field,
    };
    expect(fields['target']!.type, 'p.CommandData');
    expect(fields['target']!.wireElementTypes, contains('p.CommandData'));
    expect(fields['targets']!.type, 'List<p.CommandData>');
    expect(fields['targets']!.wireElementTypes, contains('p.CommandData'));
  });

  // #1287 review: the value's generated wire includes inherited fields, so an
  // imported payload inheriting a non-encodable one must stay fail-closed.
  test('an imported payload judges its inherited fields too', () async {
    final ir = await _resolveFiles({
      'contract.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          '@ZorphyValue()\n'
          'abstract class \$Base {\n'
          '  Stream<int> get events;\n'
          '  String get id;\n'
          '}\n'
          '@ZorphyValue()\n'
          'abstract class \$Child extends \$Base {\n'
          '  String get note;\n'
          '}\n',
      'intents.dart':
          "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
          "import 'contract.dart';\n"
          "part 'intents.zorphy.dart';\n"
          '@ZorphyIntent(replaySafe: true)\n'
          'abstract class \$Cmd {\n'
          '  Child get child;\n'
          '}\n',
    });

    expect(
      ir.diagnostics.map((diagnostic) => diagnostic.codeName),
      contains('ZORPHY_E004'),
    );
    expect(
      ir
          .rootFor('Cmd')!
          .fields
          .singleWhere((f) => f.name == 'child')
          .hasCanonicalCommandForm,
      isFalse,
    );
  });

  // #1287 review: a generic union root's static fromWire cannot name its
  // class type parameters, so it is rejected before its variants are read.
  test('a generic union root is fail-closed', () async {
    final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'probe.zorphy.dart';

@ZorphyUnion()
abstract class \$Payload<T> {
  factory \$Payload.ok() = \$PayloadOk;
}

class \$PayloadOk implements \$Payload<int> {
  const \$PayloadOk();
}

@ZorphyIntent(replaySafe: true)
abstract class \$Cmd {
  Payload<int> get payload;
}
''');

    expect(
      ir.diagnostics.map((diagnostic) => diagnostic.codeName),
      contains('ZORPHY_E004'),
    );
    expect(
      ir
          .rootFor('Cmd')!
          .fields
          .singleWhere((f) => f.name == 'payload')
          .hasCanonicalCommandForm,
      isFalse,
    );
  });
}
