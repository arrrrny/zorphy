part of '../zorphy_contract_extractor.dart';

/// Extraction logic for [ZorphyContractExtractor] split out of the
/// facade in issue #1347 so no single hand-written file approaches the
/// 600-LOC ceiling. Every member is library-private (`_`) and is
/// invoked through this extension, which stays in scope across the
/// library's parts.
extension _ZorphyContractExtractorVariants on ZorphyContractExtractor {
  /// The concrete members of [union], declared `explicitSubTypes:` first, then
  /// the in-library implementers the generator infers from the sealed graph.
  List<ClassElement> _unionMembers({
    required ClassElement union,
    required DartObject? annotation,
  }) {
    final unionName = union.name ?? '';
    final members = <ClassElement>[];
    final seenByName = <String, ClassElement>{};

    /// Adds [element] as a union member. A simple name already held by a
    /// *different* class is a real collision: emitting both variants would
    /// produce two groups with the same bare `concreteClassName` that
    /// `variant_group.dart` refers to unprefixed, so the generated suite
    /// would not compile. The member is reported rather than dropped
    /// silently — the previous name-only dedupe skipped it with no signal.
    void addMember(ClassElement element) {
      final name = element.name ?? '';
      final existing = seenByName[name];
      if (existing == null) {
        seenByName[name] = element;
        members.add(element);
      } else if (existing != element) {
        throw StateError(
          'ZorphyContractExtractor: union "${union.name ?? ''}" has two '
          'distinct members named "$name"; union members must be '
          'distinguishable by simple name so the generated contract suite '
          'compiles — rename one of them.',
        );
      }
    }

    for (final type in <DartType>[
      ...ContractExtractionHelpers._typeListField(
        annotation,
        'explicitSubTypes',
      ),
      ...ContractExtractionHelpers._typeListField(annotation, 'subTypes'),
    ]) {
      final element = type.element;
      if (element is ClassElement && element.typeParameters.isEmpty) {
        addMember(element);
      }
    }
    for (final candidate in union.library.classes) {
      final name = candidate.name ?? '';
      if (name.isEmpty) continue;
      if (name == unionName) continue;
      if (!name.startsWith(r'$')) continue;
      if (candidate.typeParameters.isNotEmpty) continue;
      final implementsUnion = candidate.allSupertypes.any(
        (InterfaceType supertype) => supertype.element == union,
      );
      if (implementsUnion) addMember(candidate);
    }
    return List<ClassElement>.unmodifiable(members);
  }

  List<ZorphyContractVariantSpec> _unionVariants({
    required ClassElement union,
    required DartObject? annotation,
    required String sourceLibraryUri,
    required Set<String> extraImports,
  }) {
    final members = _unionMembers(union: union, annotation: annotation);

    return List<ZorphyContractVariantSpec>.unmodifiable(
      <ZorphyContractVariantSpec>[
        for (final member in members)
          _variant(
            element: member,
            concreteClassName: ContractExtractionHelpers._concreteName(
              member.name ?? '',
            ),
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: <String>{union.name ?? '', member.name ?? ''},
          ),
      ],
    );
  }

  ZorphyContractVariantSpec _variant({
    required ClassElement element,
    required String concreteClassName,
    required String sourceLibraryUri,
    required Set<String> extraImports,
    required Set<String> visited,
  }) {
    final fields = _fields(
      element: element,
      ownerName: concreteClassName,
      sourceLibraryUri: sourceLibraryUri,
      extraImports: extraImports,
      visited: visited,
    );
    return ZorphyContractVariantSpec(
      concreteClassName: concreteClassName,
      fields: fields,
      pointerPaths: _pointerPaths(fields),
      // Every archetype kind routes `copyWith` through
      // `_zorphyCopyWithIdentical(field, _sentinel)`, so an explicit null clears.
      supportsNullableClear: true,
    );
  }

  /// The variant a field of type [element] samples.
  ///
  /// A sealed union has no `fromTrusted` of its own, so a field typed as the
  /// union samples its first concrete member instead — a valid value of the
  /// declared type. A record samples itself.
  ZorphyContractVariantSpec? _nestedVariant({
    required ClassElement element,
    required _ArchetypeAnnotation annotation,
    required String sourceLibraryUri,
    required Set<String> extraImports,
    required Set<String> visited,
  }) {
    if (annotation.kind == ZorphyArchetypeKind.union) {
      for (final member in _unionMembers(
        union: element,
        annotation: annotation.constant,
      )) {
        final name = member.name ?? '';
        if (name.isEmpty) continue;
        if (visited.contains(name)) continue;
        return _variant(
          element: member,
          concreteClassName: ContractExtractionHelpers._concreteName(name),
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: <String>{...visited, name},
        );
      }
      return null;
    }
    return _variant(
      element: element,
      concreteClassName: ContractExtractionHelpers._concreteName(
        element.name ?? '',
      ),
      sourceLibraryUri: sourceLibraryUri,
      extraImports: extraImports,
      visited: visited,
    );
  }
}
