import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:meta/meta.dart';

import 'zorphy_contract_spec.dart';

part 'zorphy_contract_extractor_helpers.dart';
part 'zorphy_contract_extractor/field_extraction.dart';
part 'zorphy_contract_extractor/variant_extraction.dart';

/// Extracts [ZorphyContractSpec] descriptors from resolved libraries carrying
/// `@ZorphyValue`, `@ZorphyEntity` or `@ZorphyUnion`.
///
/// Strictly typed throughout: every traversal is over `ClassElement`,
/// `GetterElement`, `DartType` or `DartObject` — no `dynamic`, which the
/// consumers' `ZFA001` gate rejects.
///
/// Facade: the public entry points live here and the private extraction logic
/// lives in the cohesive sibling parts under `zorphy_contract_extractor/`
/// (`field_extraction.dart`, `variant_extraction.dart`) plus the leaf helpers
/// in `zorphy_contract_extractor_helpers.dart`, so no hand-written file
/// approaches the 600-LOC ceiling (issue #1347). All are `part`s of this one
/// library, so the public import path and every public signature are unchanged.
final class ZorphyContractExtractor {
  const ZorphyContractExtractor({
    this.typeOverrides = const <String, String>{},
  });

  /// Declared escape hatch for a field whose type the build cannot resolve.
  ///
  /// A field typed with a class the generator writes into the part
  /// (`List<AppFailure>`) resolves to `InvalidType` while that part is being
  /// built, and the referenced name is gone from the type itself. A consumer
  /// that wants those rows declares the type here instead of the writer
  /// scraping the declaration:
  ///
  /// ```yaml
  /// zorphy:zorphy_contract_test:
  ///   options:
  ///     type_overrides:
  ///       CompositeAbortFailure.failures: AppFailure
  /// ```
  ///
  /// Keys are `<ConcreteClassName>.<field>` (a `fieldItem`/`fieldKey`/`fieldValue`
  /// element inherits its field's entry) or a bare field name.
  final Map<String, String> typeOverrides;

  static const Set<String> _archetypeAnnotations = <String>{
    'ZorphyValue',
    'ZorphyEntity',
    'ZorphyUnion',
    'ZorphyState',
    'ZorphyIntent',
  };

  /// Every archetype declaration in [library], in declaration order.
  List<ZorphyContractSpec> extractFromLibrary(LibraryElement library) {
    final specs = <ZorphyContractSpec>[];
    for (final element in library.classes) {
      final spec = extractFromClass(element);
      if (spec != null) specs.add(spec);
    }
    return List<ZorphyContractSpec>.unmodifiable(specs);
  }

  /// The spec for one archetype, or `null` when it carries no Zorphy annotation.
  ZorphyContractSpec? extractFromClass(ClassElement element) {
    final annotation = ContractExtractionHelpers._zorphyAnnotation(element);
    if (annotation == null) return null;
    final rawName = element.name;
    if (rawName == null || rawName.isEmpty) return null;
    // A generic archetype (`$AsyncSlice<T>`) generates generic members, so
    // `AsyncSlice.fromWire` is not callable without type arguments and no suite
    // can be written for it. Skipping keeps the output compilable.
    if (element.typeParameters.isNotEmpty) return null;

    final library = element.library;
    final sourceLibraryUri = library.uri.toString();
    final extraImports = <String>{};
    // Every v3 archetype names the tag field `discriminator`, defaulting to
    // `kind` (`package:zorphy_annotation`'s `ZorphyUnion`/`ZorphyValue`/…).
    final discriminatorKey =
        ContractExtractionHelpers._stringField(
          annotation.constant,
          'discriminator',
        ) ??
        ContractExtractionHelpers._stringField(
          annotation.constant,
          'discriminatorKey',
        ) ??
        'kind';

    if (annotation.kind == ZorphyArchetypeKind.union) {
      return ZorphyContractSpec(
        sourceLibraryUri: sourceLibraryUri,
        archetypeName: ContractExtractionHelpers._concreteName(rawName),
        kind: ZorphyArchetypeKind.union,
        discriminatorKey: discriminatorKey,
        extraImports: ContractExtractionHelpers._sortedImports(
          extraImports,
          sourceLibraryUri,
        ),
        variants: _unionVariants(
          union: element,
          annotation: annotation.constant,
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
        ),
      );
    }

    // Extract before reading `extraImports`: extraction is what records the
    // libraries the fields reference.
    final variant = _variant(
      element: element,
      concreteClassName: ContractExtractionHelpers._concreteName(rawName),
      sourceLibraryUri: sourceLibraryUri,
      extraImports: extraImports,
      visited: <String>{rawName},
    );
    final isIntent = annotation.kind == ZorphyArchetypeKind.intent;
    return ZorphyContractSpec(
      sourceLibraryUri: sourceLibraryUri,
      archetypeName: ContractExtractionHelpers._concreteName(rawName),
      kind: annotation.kind,
      discriminatorKey: discriminatorKey,
      extraImports: ContractExtractionHelpers._sortedImports(
        extraImports,
        sourceLibraryUri,
      ),
      variants: <ZorphyContractVariantSpec>[variant],
      replaySafe: isIntent
          ? ContractExtractionHelpers._boolField(
              annotation.constant,
              'replaySafe',
            )
          : null,
      intentName: isIntent
          ? (ContractExtractionHelpers._stringField(
                  annotation.constant,
                  'name',
                ) ??
                ContractExtractionHelpers._concreteName(rawName))
          : null,
      digestFieldNames: isIntent
          ? ContractExtractionHelpers._symbolFieldNames(
              annotation.constant,
              'identity',
            )
          : const <String>[],
    );
  }
}
