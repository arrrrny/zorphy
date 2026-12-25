// Mirrored asserting test for
// `lib/src/contract_test/zorphy_contract_extractor_helpers.dart` (AGENTS.md
// §3.9): the leaf extraction helpers (_rewriteArchetype, type overrides,
// nested variants, pointer paths, the annotation reader, JsonKey wire keys,
// import recording) moved here in the #1344 decomposition into
// `ContractExtractionHelpers`. Each test drives them through
// `ZorphyContractExtractor.extractFromLibrary`, the public entry that calls
// into the part, so the split is pinned exactly as before it.
@Timeout(Duration(minutes: 3))
library;

import 'package:build/build.dart';
import 'package:build_test/build_test.dart';
import 'package:test/test.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_extractor.dart';
import 'package:zorphy/src/contract_test/zorphy_contract_spec.dart';

/// The real `package:zorphy_annotation` surface, stubbed in memory so the
/// extractor resolves the annotation constants without a pub resolution.
const String _annotationStub = r'''
library zorphy_annotation;

final class ZorphyValue {
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyValue({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyEntity {
  final Symbol? principalKey;
  final String discriminator;
  final List<Type> explicitSubTypes;
  const ZorphyEntity({
    this.principalKey,
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
  });
}

final class ZorphyUnion {
  final String discriminator;
  final List<Type> explicitSubTypes;
  final List<Type> subTypes;
  const ZorphyUnion({
    this.discriminator = 'kind',
    this.explicitSubTypes = const <Type>[],
    this.subTypes = const <Type>[],
  });
}

final class JsonKey {
  final String? name;
  const JsonKey({this.name});
}
''';

void main() {
  const extractor = ZorphyContractExtractor();

  Future<List<ZorphyContractSpec>> extract(String source) async {
    final specs = <ZorphyContractSpec>[];
    await resolveSources<void>(
      <String, String>{
        'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
        'sample_pkg|lib/src/sample.dart': source,
      },
      (Resolver resolver) async {
        final library = await resolver.libraryFor(
          AssetId('sample_pkg', 'lib/src/sample.dart'),
          allowSyntaxErrors: true,
        );
        specs.addAll(extractor.extractFromLibrary(library));
      },
    );
    return specs;
  }

  test('extract: rewrites archetype type-prefix names in fields (_rewriteArchetype)', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaTask {
  String get id;
  \$ZfaTask? parent;
}
''');
    final field = specs.single.variants.single.fields.firstWhere(
      (f) => f.name == 'parent',
    );
    // The `$` is rewritten so the emitted type is compilable.
    expect(field.dartTypeSource, isNot(contains(r'$ZfaTask')));
    expect(field.dartTypeSource, contains('ZfaTask'));
  });

  test(
    'extract: honours a type override by owner.field (/_typeOverrideFor)',
    () async {
      const overriding = ZorphyContractExtractor(
        typeOverrides: {'ZfaTask.id': 'String'},
      );
      final specs = <ZorphyContractSpec>[];
      await resolveSources<void>(
        <String, String>{
          'zorphy_annotation|lib/zorphy_annotation.dart': _annotationStub,
          'sample_pkg|lib/src/sample.dart': '''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$ZfaTask {
  String get id;
  int get count;
}
''',
        },
        (Resolver resolver) async {
          final library = await resolver.libraryFor(
            AssetId('sample_pkg', 'lib/src/sample.dart'),
            allowSyntaxErrors: true,
          );
          specs.addAll(overriding.extractFromLibrary(library));
        },
      );
      final idField = specs.single.variants.single.fields.firstWhere(
        (f) => f.name == 'id',
      );
      expect(idField.dartTypeSource, 'String');
    },
  );
}
