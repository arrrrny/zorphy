// Regression tests for issue #972: a union variant's COMPUTED getter
// (`String? get documentId => null;`) was re-emitted as a STORED wire field.
//
// The defect: `HierarchyResolver._declaredFields` read every getter as a
// payload field, so a body-carrying getter became a constructor parameter, a
// strict-mode wire key, and a `copyWith` / lens / descriptor member. The
// generated leaf then stored `final String? documentId`, `fromWire` decoded a
// payload value the variant's invariant says can never exist, and strict mode
// listed the key among the declared ones instead of refusing it.
//
// The fix emits the getter VERBATIM (no storage, no wire key) and hides the
// name from every inherited-field union below it, so an ancestor's abstract
// declaration is satisfied by the getter rather than re-stored.
//
// The IR is built from resolved analyzer elements (the view the generator
// sees) and the composed output is compiled AND run against
// `package:zorphy_annotation` in a probe package.

@Timeout(Duration(minutes: 8))
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';

import '../support/probe_analysis_options.dart';

import 'package:zorphy/src/emission/archetype_composer.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

const _annotationImport =
    "import 'package:zorphy_annotation/zorphy_annotation.dart';\n";

/// Resolves [sources] and composes the v3 fragment, returning the IR and the
/// emitted source.
Future<(PolymorphicIr, String)> _compose(Map<String, String> sources) async {
  final root = Directory('test/.issue972_tmp').absolute.path;
  Directory(root).createSync(recursive: true);
  final fixture = Directory(root).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  for (final entry in sources.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final libraryPath = '${fixture.path}/nodes.dart';
  final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
  final resolved =
      await collection
              .contextFor(libraryPath)
              .currentSession
              .getResolvedLibrary(libraryPath)
          as ResolvedLibraryResult;
  final ir = HierarchyResolver.resolveLibrary(resolved.element);
  final composed = const ArchetypeComposer().compose(ir);
  await collection.dispose();
  return (ir, composed);
}

String _tight(String out) => out
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(',)', ')')
    .replaceAll(',]', ']')
    .replaceAll(',}', '}');

/// The two files a real build writes for the fixture declared in [source]: the
/// author's library, its `part` directive repointed at [name], and the composed
/// fragment beside it as that library's part.
///
/// The composed fragment is NOT a library of its own. Since #1067 it re-declares
/// the plain interfaces the AUTHOR declared on an archetype — `class $Account
/// implements RegistryNames` generates `final class Account implements`
/// `ZorphyEntityBase<String>, ZorphyBoundedWireEncodable, RegistryNames` — and
/// those names live in the owning library, never in the fragment. Probing the
/// fragment as a standalone library therefore reports `implements_non_class`
/// for every forwarded name (`KeyNames`, `RegistryNames`) and proves nothing
/// about the generated code: the same fragment is valid the moment it is the
/// part of the library that declares them, which is how build_runner writes it
/// (`<library>.zorphy.dart` is a `part of` the library, #309).
Map<String, String> _library(String name, String source, String body) => {
  'lib/$name.dart': source.replaceFirst(
    "part 'nodes.zorphy.dart';",
    "part '$name.zorphy.dart';",
  ),
  'lib/$name.zorphy.dart': "part of '$name.dart';\n\n$body",
};

/// Creates a probe package depending on this checkout's annotations, writes
/// [files] under its `lib/` and `bin/`, runs `pub get`, and returns its path.
Directory _probe(Map<String, String> files) {
  final probe = Directory('test/.issue972_analyze').absolute.path;
  Directory(probe).createSync(recursive: true);
  final fixture = Directory(probe).createTempSync('fixture_');
  addTearDown(() {
    final rootDir = fixture.parent;
    if (rootDir.existsSync()) rootDir.deleteSync(recursive: true);
  });
  File('${fixture.path}/pubspec.yaml').writeAsStringSync(
    'name: probe_972\n'
    'environment:\n'
    '  sdk: ">=3.11.0 <4.0.0"\n'
    'dependencies:\n'
    '  zorphy_annotation:\n'
    '    path: ${Directory.current.parent.uri.resolve('zorphy_annotation/').toFilePath()}\n',
  );
  writeProbeAnalysisOptions(fixture.path);
  Directory('${fixture.path}/lib').createSync();
  Directory('${fixture.path}/bin').createSync();
  for (final entry in files.entries) {
    File('${fixture.path}/${entry.key}').writeAsStringSync(entry.value);
  }
  final pubGet = Process.runSync('dart', [
    'pub',
    'get',
  ], workingDirectory: fixture.path);
  expect(pubGet.exitCode, 0, reason: '${pubGet.stdout}${pubGet.stderr}');
  return fixture;
}

/// The issue's reproduction, verbatim: a union root declares the member and
/// its only variant computes it.
const _documentLinkShape =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class \$DocumentLink {
  String? get documentId;
}

@ZorphyValue()
class \$PaginationLink implements \$DocumentLink {
  @override
  String? get documentId => null; // pagination addresses its own document
}
''';

/// An ABSTRACT redeclaration of an inherited getter is PAYLOAD: the variant
/// promises the value, it does not supply one, so it stays a stored field the
/// wire carries. Only a getter with a BODY computes (#972).
const _abstractOverrideShape =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

@ZorphyUnion(discriminator: 'kind')
abstract class \$AbstractRoot {
  String? get documentId;
}

@ZorphyValue()
abstract class \$AbstractLeaf implements \$AbstractRoot {
  @override
  String? get documentId;
}
''';

/// A computed getter is still a MEMBER (#972): every registry name must treat
/// it as taken, exactly like a stored field.
///
/// Under the narrowed #972 rule a getter is computed only when it OVERRIDES an
/// inherited one, so the names come from a plain interface the archetype
/// implements.
///
/// Declared the canonical way — `abstract class` with GETTERS, which is how a
/// zorphy consumer writes an archetype. Since the probe analyzes the author's
/// library beside its generated part, the fixture itself must be valid Dart: a
/// concrete `class $Account { final String id; }` with no constructor is a
/// `final_not_initialized` error, and it only ever looked fine while the
/// fragment was probed as a standalone library.
const _memberCollisionShape =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

abstract class RegistryNames {
  int get lenses;
  int get descriptor;
}

@ZorphyEntity(principalKey: #id)
abstract class \$Account implements RegistryNames {
  String get id;
  @override
  int get lenses => 1;
  @override
  int get descriptor => 2;
}

@ZorphyValue()
abstract class \$Widget implements RegistryNames {
  String get name;
  @override
  int get lenses => 1;
  @override
  int get descriptor => 2;
}
''';

/// An entity whose PRINCIPAL KEY is computed (an override of an inherited
/// getter): the descriptor must accept it and the archetype base must carry
/// its type, not the `String` default.
const _computedKeyShape =
    '$_annotationImport'
    '''
part 'nodes.zorphy.dart';

abstract class KeyNames {
  int get keyId;
}

@ZorphyEntity(principalKey: #keyId)
abstract class \$Counter implements KeyNames {
  String get label;
  @override
  int get keyId => 3;
}
''';

void main() {
  group('#972 a variant computed getter is a getter, not a wire field', () {
    test('the leaf emits the getter instead of a stored field', () async {
      final (_, out) = await _compose({'nodes.dart': _documentLinkShape});
      final tight = _tight(out);
      expect(
        tight,
        contains('@overrideString?getdocumentId=>null;'),
        reason:
            'the body is the variant\'s documented invariant; it must be '
            'emitted verbatim',
      );
      expect(
        tight,
        isNot(contains('finalString?documentId;')),
        reason: 'a computed member is not stored',
      );
      expect(
        tight,
        isNot(contains('this.documentId')),
        reason: 'a computed member is not a constructor parameter',
      );
      expect(
        tight,
        isNot(contains('PaginationLink.fromTrusted(documentId')),
        reason: 'fromTrusted must not accept what the class does not store',
      );
    });

    test(
      'an abstract redeclaration of an inherited getter stays payload',
      () async {
        final (_, out) = await _compose({'nodes.dart': _abstractOverrideShape});
        final tight = _tight(out);
        expect(
          tight,
          contains('this.documentId'),
          reason:
              'a body-less getter promises the value instead of supplying one, '
              'so it remains a stored field and a constructor parameter',
        );
        expect(
          tight,
          contains('finalString?documentId;'),
          reason:
              'payload is stored on the generated class; a computed member is '
              'not',
        );
      },
    );

    test('the computed getter is not a wire key', () async {
      final (_, out) = await _compose({'nodes.dart': _documentLinkShape});
      final tight = _tight(out);
      expect(
        tight,
        isNot(contains("rawMap['documentId']")),
        reason: 'fromWire must not decode a computed member',
      );
      expect(
        tight,
        isNot(contains("map['documentId']")),
        reason: 'toWire must not encode a computed member',
      );
      expect(
        tight,
        contains("<String>{'kind'}.contains(key)"),
        reason:
            'strict mode lists only the real payload: the discriminator, '
            'never the computed getter',
      );
    });

    test('computed getter names are excluded from registry collision sets', () async {
      final (_, out) = await _compose({'nodes.dart': _memberCollisionShape});
      final tight = _tight(out);
      expect(
        tight,
        contains('staticconstAccountLenseslensesView=AccountLenses();'),
        reason:
            'a computed getter named lenses occupies the member: the registry '
            'must move to lensesView',
      );
      expect(
        tight,
        contains('staticconstWidgetLenseslensesView=WidgetLenses();'),
      );
      expect(
        tight,
        contains(
          'staticconstZorphySingleKeyDescriptor<Account>entityDescriptor=_AccountDescriptor._();',
        ),
        reason:
            'a computed getter named descriptor occupies the member: the '
            'registry must move to entityDescriptor',
      );
      expect(
        tight,
        isNot(contains('staticconstAccountLenseslenses=')),
        reason: 'static and instance members cannot share a name',
      );
    });

    test('a computed principal key keeps its type', () async {
      final (_, out) = await _compose({'nodes.dart': _computedKeyShape});
      final tight = _tight(out);
      expect(
        tight,
        contains('implementsZorphyEntityBase<int>'),
        reason:
            'Counter.principalKey is `int get keyId`: the archetype base must '
            'agree with the getter it declares, not fall back to String',
      );
      expect(tight, contains('intgetprincipalKey=>keyId;'));
      expect(
        tight,
        isNot(contains('StringgetprincipalKey=>keyId')),
        reason: 'the declared default is only for an unresolvable key',
      );
    });

    test('the generated surface analyzes clean and the wire refuses the key', () async {
      final (_, body) = await _compose({'nodes.dart': _documentLinkShape});
      final (_, collisionBody) = await _compose({
        'nodes.dart': _memberCollisionShape,
      });
      final (_, keyBody) = await _compose({'nodes.dart': _computedKeyShape});
      final fixture = _probe({
        ..._library('emitted', _documentLinkShape, body),
        ..._library('collision', _memberCollisionShape, collisionBody),
        ..._library('computed_key', _computedKeyShape, keyBody),
        'bin/check.dart':
            "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
            "import 'package:probe_972/emitted.dart';\n"
            '\n'
            'void main() {\n'
            '  final tolerant =\n'
            '      PaginationLink.fromWire({\'documentId\': \'leaked\'});\n'
            '  final value = tolerant.getOrThrow();\n'
            '  if (value.documentId != null) {\n'
            '    throw StateError(\n'
            '      \'tolerant decode stored documentId: \${value.documentId}\',\n'
            '    );\n'
            '  }\n'
            '  if (value.toWire().containsKey(\'documentId\')) {\n'
            '    throw StateError(\'toWire emitted documentId: \${value.toWire()}\');\n'
            '  }\n'
            '  final strict = PaginationLink.fromWire(\n'
            '    {\'documentId\': \'leaked\'},\n'
            '    mode: ZorphyWireMode.strict,\n'
            '  );\n'
            '  if (strict is! BoundaryErr<PaginationLink>) {\n'
            '    throw StateError(\'strict mode accepted documentId: \$strict\');\n'
            '  }\n'
            '  final dispatched = DocumentLink.fromWire(\n'
            '    {\'kind\': \'pagination_link\', \'documentId\': \'leaked\'},\n'
            '    mode: ZorphyWireMode.strict,\n'
            '  );\n'
            '  if (dispatched is! BoundaryErr<DocumentLink>) {\n'
            '    throw StateError(\n'
            '      \'strict dispatch accepted documentId: \$dispatched\',\n'
            '    );\n'
            '  }\n'
            '}\n',
      });
      final analyze = Process.runSync('dart', [
        'analyze',
        '--fatal-infos',
        'lib/',
        'bin/',
      ], workingDirectory: fixture.path);
      expect(analyze.exitCode, 0, reason: '${analyze.stdout}${analyze.stderr}');
      final run = Process.runSync('dart', [
        'run',
        'bin/check.dart',
      ], workingDirectory: fixture.path);
      expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
    }, timeout: const Timeout(Duration(minutes: 6)));
  });
}
