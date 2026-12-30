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
  Duration get ttl;
  Uri get link;
  Set<String> get every;
}
''');

    final e004 = ir.diagnostics
        .where(
          (diagnostic) =>
              diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
        )
        .map((diagnostic) => diagnostic.message)
        .toList();
    expect(e004, hasLength(1));
    final message = e004.single;
    expect(message, contains('"every"'));
    expect(message, isNot(contains('"at"')));
    expect(message, isNot(contains('"ttl"')));
    expect(message, isNot(contains('"link"')));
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

  // arrrrny/zorphy#1277: a @ZorphyValue declared in ANOTHER library is a
  // canonical command payload once its generated class carries the wire
  // contract (`fromWire`/`toWire`). The consumer may name the `$` spec or the
  // generated class; the annotation only ever lives on the spec.
  group('an imported @ZorphyValue', () {
    const contract = '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
}

final class ImportedData implements \$ImportedData {
  @override
  final String note;
  ImportedData({required this.note});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'note': note};
  static ZorphyBoundaryResult<ImportedData> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''';

    Future<PolymorphicIr> resolveIntent(String fieldType) => _resolveFiles({
      'contract.dart': contract,
      'intents.dart':
          '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  $fieldType get target;
  String get refreshKey;
}
''',
    });

    Iterable<ZorphyDiagnostic> e004(PolymorphicIr ir) => ir.diagnostics.where(
      (diagnostic) =>
          diagnostic.code == ZorphyDiagnosticCode.e004FieldNotEncodable,
    );

    test('named by its generated class is a command payload', () async {
      final ir = await resolveIntent('ImportedData');
      expect(e004(ir), isEmpty);
    });

    test('named by its \$ spec is a command payload', () async {
      final ir = await resolveIntent(r'$ImportedData');
      expect(e004(ir), isEmpty);
    });

    test(
      'a foreign generated class paired by clean name is graded field by field',
      () async {
        final ir = await _resolveFiles({
          'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$\$ForeignPair {
  String get note;
}

final class ForeignPair implements \$\$ForeignPair {
  @override
  final String note;
  ForeignPair({required this.note});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'note': note};
  static ZorphyBoundaryResult<ForeignPair> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ForeignPairIntent {
  ForeignPair get target;
}
''',
        });
        expect(e004(ir), isEmpty);
      },
    );

    test('whose own field has no wire codec is still refused', () async {
      final ir = await _resolveFiles({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  Set<String> get ttl;
}

final class ImportedData implements \$ImportedData {
  @override
  final Set<String> ttl;
  ImportedData({required this.ttl});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'ttl': ttl.toList()};
  static ZorphyBoundaryResult<ImportedData> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
        'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ImportedData get target;
}
''',
      });
      expect(
        e004(ir).single.message,
        contains('ImportedData'),
        reason: 'the imported value is still validated field by field',
      );
    });

    // arrrrny/zorphy#1277: a sibling's generated part is a same-phase output
    // the session cannot read, so the generated class is absent even though
    // the build will write it. The spec's fields decide acceptance.
    test('whose generated part is unreadable is a command payload', () async {
      final ir = await _resolveFiles({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

part 'contract.zorphy.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
}
''',
        'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ImportedData get target;
}
''',
      });
      expect(e004(ir), isEmpty);
    });

    // arrrrny/zorphy#1277 review: an absent clean-name class is only evidence
    // of a same-phase output when the library DECLARES the generated part.
    // Without the part, no class will ever be written and the codec would
    // treat the value as a scalar (issue #606 review).
    test('whose generated part is not declared is still refused', () async {
      final ir = await _resolveFiles({
        'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
}
''',
        'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ImportedData get target;
}
''',
      });
      expect(
        e004(ir).single.message,
        contains('ImportedData'),
        reason: 'no declared part means the wire class never exists',
      );
    });

    test(
      'whose readable class carries no wire contract is still refused',
      () async {
        final ir = await _resolveFiles({
          'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
}

final class ImportedData implements \$ImportedData {
  @override
  final String note;
  ImportedData({required this.note});
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'probe.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$ScrapePageIntent {
  \$ImportedData get target;
}
''',
        });
        expect(
          e004(ir).single.message,
          contains('ImportedData'),
          reason:
              'a readable generated class without a wire contract cannot '
              'round-trip through the boundary codec',
        );
      },
    );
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

  group('survivor fixtures (recovered specs, unions, wire pairs, type args)', () {
    // L48/L55: the `element == null` branch recovers an unreadable generated
    // class from its `$` spec. Referencing the CLEAN generated name (absent,
    // same-phase output) drives the field through that recovery — a value
    // spec must read encodable, an entity spec entity-typed.
    test(
      'clean generated names absent recover to their value/entity specs',
      () async {
        final ir = await _resolveFiles({
          'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'contract.zorphy.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$Foo {
  String get bar;
}

@ZorphyEntity()
abstract class \$Bar {
  String get baz;
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$I {
  Foo get v;
  Bar get e;
}
''',
        });
        final fields = {for (final f in ir.rootFor('I')!.fields) f.name: f};
        expect(
          fields['v']!.hasCanonicalCommandForm,
          isTrue,
          reason: 'clean Foo is absent but recovers to the value spec (L48)',
        );
        expect(
          fields['e']!.isEntityTyped,
          isTrue,
          reason: 'clean Bar is absent but recovers to the entity spec (L55)',
        );
      },
    );

    // L202: a NON-generic union's plain variant (no archetype declaration) is
    // payload-checked; the `!= null` mutant would treat it as declared. The
    // plain variant carries a non-encodable Set so the payload check
    // actually refuses and the mutant is distinguishable from the correct
    // refusal.
    test(
      'a non-generic union with a non-encodable plain variant is refused',
      () async {
        final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'probe.zorphy.dart';

@ZorphyUnion()
abstract class \$U {
  factory \$U.ok(Set<String> ttl) = \$UOk;
}

class \$UOk implements \$U {
  const \$UOk(this.ttl);
  @override
  final Set<String> ttl;
}

@ZorphyIntent(replaySafe: true)
abstract class \$I {
  U get u;
}
''');
        expect(
          ir
              .rootFor('I')!
              .fields
              .singleWhere((f) => f.name == 'u')
              .hasCanonicalCommandForm,
          isFalse,
          reason:
              'the plain variant is payload-checked (L202) and its '
              'non-encodable Set refuses the union',
        );
      },
    );

    // L202 accepted case: the same plain-variant payload check passes when
    // the plain variant carries only an encodable String field.
    test(
      'a non-generic union with an encodable plain variant is accepted',
      () async {
        final ir = await _resolve('''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'probe.zorphy.dart';

@ZorphyUnion()
abstract class \$UString {
  factory \$UString.ok(String name) = \$UOkString;
}

class \$UOkString implements \$UString {
  const \$UOkString(this.name);
  @override
  final String name;
}

@ZorphyIntent(replaySafe: true)
abstract class \$IString {
  UString get u;
}
''');
        expect(
          ir
              .rootFor('IString')!
              .fields
              .singleWhere((f) => f.name == 'u')
              .hasCanonicalCommandForm,
          isTrue,
          reason:
              'the plain variant is payload-checked (L202) and the '
              'encodable String keeps the union encodable',
        );
      },
    );

    // L158: the unannotated impl `ImportedData` recovers the generated spec
    // `$ImportedData` and recurses it field by field; the non-encodable
    // Set refuses the value. Skipping the recovery (the `!= null`
    // mutant) would accept it, so the refusal must come from the spec.
    test(
      'an imported generated value with a non-encodable field is refused',
      () async {
        final ir = await _resolveFiles({
          'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$ImportedData {
  String get note;
  Set<String> get ttl;
}

final class ImportedData implements \$ImportedData {
  @override
  final String note;
  @override
  final Set<String> ttl;
  ImportedData({required this.note, required this.ttl});
  Map<String, Object?> toWire({int depth = 0, int maxDepth = 64}) =>
      <String, Object?>{'note': note, 'ttl': ttl.toList()};
  static ZorphyBoundaryResult<ImportedData> fromWire(
    Map<String, Object?> raw, {
    ZorphyWireMode mode = ZorphyWireMode.tolerant,
    int depth = 0,
    int maxDepth = 64,
  }) => throw UnimplementedError();
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$I {
  ImportedData get target;
}
''',
        });
        expect(
          ir.diagnostics.map((d) => d.codeName),
          contains('ZORPHY_E004'),
          reason: 'the imported value is recursed field by field (L158 spec recovery) and the Set field refuses it',
        );
      },
    );

    // L158: a generated class with no annotation AND no readable wire pair has
    // its spec recovery as the ONLY encodability path; the `!= null` mutant
    // would skip the recovery and refuse it.
    test(
      'a generated class with no wire pair recovers via its spec (L158)',
      () async {
        final ir = await _resolveFiles({
          'contract.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$Foo {
  String get bar;
}

class Foo implements \$Foo {
  @override
  final String bar;
  Foo(this.bar);
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'contract.dart';

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$I {
  Foo get target;
}
''',
        });
        expect(
          ir
              .rootFor('I')!
              .fields
              .singleWhere((f) => f.name == 'target')
              .hasCanonicalCommandForm,
          isTrue,
          reason: 'Foo has no annotation and no wire pair, so the spec recovery (L158) is the encodability path',
        );
      },
    );

    // L314: the trailing-? strip in _typeArguments. A nullable list of a
    // prefixed unreadable spec must keep the written prefix to recover it.
    test(
      'a nullable generic recovers its prefixed unreadable element (L314)',
      () async {
        final ir = await _resolveFiles({
          'p.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
part 'p.zorphy.dart';

@ZorphyValue(discriminator: 'kind')
abstract class \$Missing {
  String get x;
}
''',
          'intents.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';
import 'p.dart' as p;

part 'intents.zorphy.dart';

@ZorphyIntent(replaySafe: false)
abstract class \$I {
  List<p.Missing>? get items;
}
''',
        });
        expect(
          ir
              .rootFor('I')!
              .fields
              .singleWhere((f) => f.name == 'items')
              .hasCanonicalCommandForm,
          isTrue,
          reason: 'the nullable list recovers the prefixed unreadable element via its written spelling (L314)',
        );
      },
    );
  });
}
