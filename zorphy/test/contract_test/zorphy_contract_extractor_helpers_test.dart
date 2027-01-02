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

final class ZorphyField<T extends Object?, V extends Object?> {
  final String name;
  final String jsonKey;
  final String? wireName;
  final bool ignore;
  final bool includeInDigest;
  const ZorphyField({
    this.name = '',
    this.jsonKey = '',
    this.wireName,
    this.ignore = false,
    this.includeInDigest = true,
  });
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
  int get id;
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

  test('extract: honors @ZorphyField(wireName:) over @JsonKey(name:) regardless of order (G4)', () async {
    final specs = await extract('''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class \$UserRef {
  @ZorphyField(wireName: 'user_id')
  String get userId;

  @JsonKey(name: 'legacy_id')
  String get legacyId;

  @JsonKey(name: 'old_name')
  @ZorphyField(wireName: 'preferred_name')
  String get renamed;
}
''');
    final fields = {
      for (final f in specs.single.variants.single.fields) f.name: f.wireKey,
    };
    expect(fields['userId'], 'user_id');
    expect(fields['legacyId'], 'legacy_id');
    expect(fields['renamed'], 'preferred_name');
  });

  test(
    'extract: strips all leading \$ from archetype concreteName (G4)',
    () async {
      final specs = await extract(r'''
import 'package:zorphy_annotation/zorphy_annotation.dart';

@ZorphyValue()
abstract class $$PaymentMethod {
  String get code;
}
''');
      expect(specs.single.archetypeName, 'PaymentMethod');
      expect(specs.single.variants.single.concreteClassName, 'PaymentMethod');
    },
  );
}
