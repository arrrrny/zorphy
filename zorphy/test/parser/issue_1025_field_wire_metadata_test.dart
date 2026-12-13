// Parser coverage for the first-party field wire metadata (zorphy#1025):
// `@ZorphyField(wireName:, ignore:)` is read FIRST, and `@JsonKey(name:)` is
// still recognized by analyzer URI so `zorphy_annotation` needs no
// compile-time `json_annotation` dependency.

import 'dart:io';

import 'package:analyzer/dart/analysis/analysis_context_collection.dart';
import 'package:analyzer/dart/analysis/results.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/parser/hierarchy_resolver.dart';
import 'package:zorphy/src/parser/polymorphic_ir.dart';

void main() {
  Future<PolymorphicIr> resolve(String source) async {
    final root = Directory('test/.resolver_1025_tmp').absolute.path;
    Directory(root).createSync(recursive: true);
    final fixture = Directory(root).createTempSync('fixture_');
    addTearDown(() => fixture.deleteSync(recursive: true));
    final path = '${fixture.path}/nodes.dart';
    File(path).writeAsStringSync(source);
    final collection = AnalysisContextCollection(includedPaths: [fixture.path]);
    final resolved =
        await collection
                .contextFor(path)
                .currentSession
                .getResolvedLibrary(path)
            as ResolvedLibraryResult;
    final ir = HierarchyResolver.resolveLibrary(resolved.element);
    await collection.dispose();
    return ir;
  }

  test('reads @ZorphyField(wireName:, ignore:) and @JsonKey(name:)', () async {
    final ir = await resolve(
      "import 'package:json_annotation/json_annotation.dart';\n"
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
      '''
part 'nodes.zorphy.dart';

@ZorphyValue()
abstract class \$Record {
  @ZorphyField(wireName: 'id')
  String get identifier;

  @ZorphyField(ignore: true)
  String get cache;

  @JsonKey(name: 'display_name')
  String get displayName;

  @ZorphyField(wireName: 'first_wins')
  @JsonKey(name: 'second_loses')
  String get both;
}
''',
    );

    final record = ir.nodeFor(r'$Record')!;
    expect(
      {
        for (final field in record.fields)
          field.name: (field.wireName, field.isIgnored),
      },
      {
        'identifier': ('id', false),
        'cache': (null, true),
        'displayName': ('display_name', false),
        'both': ('first_wins', false),
      },
    );
  });

  test('reads the annotations off a real field declaration too', () async {
    final ir = await resolve(
      "import 'package:zorphy_annotation/zorphy_annotation.dart';\n"
      '''
part 'nodes.zorphy.dart';

@ZorphyValue()
class \$Credential {
  @ZorphyField(wireName: 'token_value')
  final String token = '';

  const \$Credential();
}
''',
    );

    final credential = ir.nodeFor(r'$Credential')!;
    expect(credential.fields.single.wireName, 'token_value');
  });
}
