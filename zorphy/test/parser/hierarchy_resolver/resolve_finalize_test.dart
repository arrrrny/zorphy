// Paired test for lib/src/parser/hierarchy_resolver/resolve_finalize.dart: the
// element readers that finish a node's field metadata and the intent-digest
// identity check that finalizes a node tree. `_includeInDigest`
// (zorphy#1273) defaults to true and reads
// `@ZorphyField(includeInDigest: false)` from whichever declaration carries
// the annotation; `_checkIntentDigestIdentity` reports E009/E010 there too,
// asserted through the resolver's public entry point.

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
  final root = Directory('test/.resolve_finalize_tmp').absolute.path;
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
  group('_includeInDigest (zorphy#1273)', () {
    late PolymorphicIr ir;

    setUpAll(() async {
      ir = await _resolve(
        '$_annotationImport'
        '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$GetterDoc {
  @ZorphyField(includeInDigest: false)
  String get listed;

  @ZorphyField(includeInDigest: true)
  String get kept;

  String get plain;
}

@ZorphyValue()
final class \$SeedDoc {
  @ZorphyField(includeInDigest: false)
  final String hidden = '';

  final String plain = '';

  const \$SeedDoc({required this.plain});
}
''',
      );
    });

    test('defaults to true for an unannotated element', () {
      expect(_field(ir, r'$GetterDoc', 'plain').includeInDigest, isTrue);
    });

    test('an explicit false on the getter excludes the field', () {
      expect(_field(ir, r'$GetterDoc', 'listed').includeInDigest, isFalse);
    });

    test('an explicit true stays included', () {
      expect(_field(ir, r'$GetterDoc', 'kept').includeInDigest, isTrue);
    });

    test('reads the annotation from a real field', () {
      expect(_field(ir, r'$SeedDoc', 'hidden').includeInDigest, isFalse);
      expect(_field(ir, r'$SeedDoc', 'plain').includeInDigest, isTrue);
    });
  });

  group('_checkIntentDigestIdentity (zorphy#1273)', () {
    Iterable<ZorphyDiagnostic> digestDiagnostics(PolymorphicIr ir) =>
        ir.diagnostics.where(
          (diagnostic) =>
              diagnostic.code ==
                  ZorphyDiagnosticCode.e009InvalidIntentIdentity ||
              diagnostic.code == ZorphyDiagnosticCode.e010RedactedInDigest,
        );

    Future<PolymorphicIr> resolveIntent(String body) => _resolve(
      '$_annotationImport'
      "part 'nodes.zorphy.dart';\n"
      '$body',
    );

    test('a valid scoped identity is clean', () async {
      final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$ScopedIntent {
  String get target;
  String get requestSlots;
}
''');

      expect(digestDiagnostics(ir), isEmpty);
    });

    test('an identity entry naming no payload field is E009', () async {
      final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true, identity: [#missing])
abstract class \$MissingIntent {
  String get target;
}
''');

      final diagnostic = digestDiagnostics(ir).single;
      expect(diagnostic.code, ZorphyDiagnosticCode.e009InvalidIntentIdentity);
      expect(diagnostic.nodeName, r'$MissingIntent');
      expect(diagnostic.message, contains('"missing"'));
      expect(diagnostic.message, contains('not a payload field'));
      expect(
        diagnostic.message,
        contains('--> fix: name a visible, digest-included field or remove it'),
      );
    });

    test('an identity entry naming an ignored field is E009', () async {
      final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true, identity: [#nonce])
abstract class \$IgnoredIntent {
  @ZorphyField(ignore: true)
  String get nonce;
  String get target;
}
''');

      final diagnostic = digestDiagnostics(ir).single;
      expect(diagnostic.code, ZorphyDiagnosticCode.e009InvalidIntentIdentity);
      expect(diagnostic.message, contains('ignored'));
    });

    test(
      'an identity entry contradicting includeInDigest: false is E009',
      () async {
        final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true, identity: [#requestSlots])
abstract class \$ExcludedIntent {
  @ZorphyField(includeInDigest: false)
  String get requestSlots;
  String get target;
}
''');

        final diagnostic = digestDiagnostics(ir).single;
        expect(diagnostic.code, ZorphyDiagnosticCode.e009InvalidIntentIdentity);
        expect(diagnostic.message, contains('includeInDigest: false'));
      },
    );

    test('a redacted field in the digest is E010', () async {
      final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true)
abstract class \$SecretIntent {
  @ZorphyRedacted()
  String get token;
  String get target;
}
''');

      final diagnostic = digestDiagnostics(ir).single;
      expect(diagnostic.code, ZorphyDiagnosticCode.e010RedactedInDigest);
      expect(diagnostic.nodeName, r'$SecretIntent');
      expect(diagnostic.message, contains('"token"'));
    });

    test(
      'a descendant identity re-including an ancestor secret is E010',
      () async {
        final ir = await resolveIntent('''
@ZorphyIntent(replaySafe: true, identity: [#target])
abstract class \$BaseIntent {
  @ZorphyRedacted()
  String get token;
  String get target;
}

@ZorphyIntent(replaySafe: true, identity: [#target, #token])
abstract class \$LeafIntent implements \$BaseIntent {
}
''');

        final e010 = digestDiagnostics(ir)
            .where(
              (diagnostic) =>
                  diagnostic.code == ZorphyDiagnosticCode.e010RedactedInDigest,
            )
            .toList();
        expect(
          e010.map((diagnostic) => diagnostic.nodeName),
          [r'$LeafIntent'],
          reason:
              'the base selection excludes the secret; only the leaf '
              're-includes it',
        );
        expect(e010.single.message, contains('"token"'));
      },
    );
  });
}
