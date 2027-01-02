part of '../zorphy_contract_extractor.dart';

/// Extraction logic for [ZorphyContractExtractor] split out of the
/// facade in issue #1347 so no single hand-written file approaches the
/// 600-LOC ceiling. Every member is library-private (`_`) and is
/// invoked through this extension, which stays in scope across the
/// library's parts.
extension _ZorphyContractExtractorFields on ZorphyContractExtractor {
  List<ZorphyContractFieldSpec> _fields({
    required ClassElement element,
    required String ownerName,
    required String sourceLibraryUri,
    required Set<String> extraImports,
    required Set<String> visited,
  }) {
    final specs = <ZorphyContractFieldSpec>[];
    final seen = <String>{};

    // Inherited archetype getters first, then the declaration's own, so the
    // emitted order is stable across runs.
    final owners = <ClassElement>[
      for (final supertype in element.allSupertypes)
        if (supertype.element is ClassElement &&
            (supertype.element.name ?? '').startsWith(r'$'))
          supertype.element as ClassElement,
      element,
    ];

    for (final owner in owners) {
      for (final getter in owner.getters) {
        if (getter.isStatic || getter.isPrivate) continue;
        // State fields are either abstract (`String get id;`) or field-backed
        // (`final String id;`, whose getter is induced by the field). A
        // computed getter (`bool get hasError => ...`) is
        // `isOriginGetterSetter` — it has no wire key, and treating one as a
        // field would invent a `fromWire` row for a key the wire has not got.
        if (!getter.isAbstract && getter.variable.isOriginGetterSetter) {
          continue;
        }
        final name = getter.name ?? '';
        if (name.isEmpty) continue;
        if (name == 'hashCode') continue;
        if (name == 'runtimeType') continue;
        if (!seen.add(name)) continue;
        final digestFlags = ContractExtractionHelpers._digestFlags(getter);
        specs.add(
          _fieldSpec(
            name: name,
            wireKey: ContractExtractionHelpers._wireKey(getter, name),
            // `GetterElement.type` is the getter's *function* type
            // (`String Function()`), not the property's type.
            dartType: getter.returnType,
            ownerName: ownerName,
            library: owner.library,
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
            includeInDigest: digestFlags.includeInDigest,
            isIgnored: digestFlags.isIgnored,
          ),
        );
      }
    }
    return List<ZorphyContractFieldSpec>.unmodifiable(specs);
  }

  ZorphyContractFieldSpec _fieldSpec({
    required String name,
    required String wireKey,
    required DartType dartType,
    required String ownerName,
    required LibraryElement library,
    required String sourceLibraryUri,
    required Set<String> extraImports,
    required Set<String> visited,
    bool includeInDigest = true,
    bool isIgnored = false,
  }) {
    final isNullable = dartType.nullabilitySuffix == NullabilitySuffix.question;
    // An override replaces the *emitted* type name too: an unresolved field is
    // typed `InvalidType`, which would otherwise render as an uncompilable
    // `InvalidType` in the generated literal.
    //
    // A container keeps its own name: `List<AppFailure>` stays a list, and its
    // element inherits the entry (`failuresItem` ->
    // `CompositeAbortFailure.failures`).
    final overrideName = _typeOverrideFor(ownerName, name);
    final rawDisplay = ContractExtractionHelpers._rewriteArchetype(
      dartType.getDisplayString(),
    );
    final isContainer =
        rawDisplay.startsWith('List<') ||
        rawDisplay.startsWith('Set<') ||
        rawDisplay.startsWith('Map<');
    final display = overrideName != null && !isContainer
        ? overrideName
        : rawDisplay;
    final nonNullDisplay = display.endsWith('?')
        ? display.substring(0, display.length - 1)
        : display;
    ContractExtractionHelpers._recordImport(
      dartType,
      sourceLibraryUri,
      extraImports,
    );

    ZorphyContractFieldSpec spec(ContractFieldTypeKind kind) =>
        ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: kind,
          isNullable: isNullable,
          includeInDigest: includeInDigest,
          isIgnored: isIgnored,
        );

    if (dartType.isDartCoreString) return spec(ContractFieldTypeKind.string);
    if (dartType.isDartCoreInt) return spec(ContractFieldTypeKind.int);
    if (dartType.isDartCoreDouble) return spec(ContractFieldTypeKind.double);
    if (dartType.isDartCoreNum) return spec(ContractFieldTypeKind.num);
    if (dartType.isDartCoreBool) return spec(ContractFieldTypeKind.bool);

    switch (dartType.element?.name) {
      case 'DateTime':
        return spec(ContractFieldTypeKind.dateTime);
      case 'Duration':
        return spec(ContractFieldTypeKind.duration);
      case 'Uri':
        return spec(ContractFieldTypeKind.uri);
      case 'BigInt':
        return spec(ContractFieldTypeKind.bigInt);
      case 'Uint8List':
        return spec(ContractFieldTypeKind.uint8List);
    }

    final element = dartType.element;
    if (element is EnumElement) {
      return ZorphyContractFieldSpec(
        name: name,
        wireKey: wireKey,
        dartTypeSource: display,
        typeKind: ContractFieldTypeKind.enumType,
        isNullable: isNullable,
        includeInDigest: includeInDigest,
        isIgnored: isIgnored,
        enumValues: <String>[
          for (final constant in element.constants)
            if ((constant.name ?? '').isNotEmpty) constant.name!,
        ],
      );
    }

    if (dartType is ParameterizedType) {
      final args = dartType.typeArguments;
      if (dartType.isDartCoreList && args.length == 1) {
        final elemSpec = _fieldSpec(
          name: '${name}Item',
          wireKey: '${wireKey}Item',
          dartType: args.first,
          ownerName: ownerName,
          library: library,
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: visited,
        );
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          // Composed from the element's resolved name so an overridden or
          // `$`-rewritten element is reflected in the container's spelling.
          dartTypeSource:
              'List<${elemSpec.dartTypeSource}>${isNullable ? '?' : ''}',
          typeKind: ContractFieldTypeKind.list,
          isNullable: isNullable,
          includeInDigest: includeInDigest,
          isIgnored: isIgnored,
          elementType: elemSpec,
        );
      }
      if (dartType.isDartCoreSet && args.length == 1) {
        final elemSpec = _fieldSpec(
          name: '${name}Item',
          wireKey: '${wireKey}Item',
          dartType: args.first,
          ownerName: ownerName,
          library: library,
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: visited,
        );
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource:
              'Set<${elemSpec.dartTypeSource}>${isNullable ? '?' : ''}',
          typeKind: ContractFieldTypeKind.set,
          isNullable: isNullable,
          includeInDigest: includeInDigest,
          isIgnored: isIgnored,
          elementType: elemSpec,
        );
      }
      if (dartType.isDartCoreMap && args.length == 2) {
        final keySpec = _fieldSpec(
          name: '${name}Key',
          wireKey: '${wireKey}Key',
          dartType: args[0],
          ownerName: ownerName,
          library: library,
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: visited,
        );
        final valSpec = _fieldSpec(
          name: '${name}Value',
          wireKey: '${wireKey}Value',
          dartType: args[1],
          ownerName: ownerName,
          library: library,
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: visited,
        );
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource:
              'Map<${keySpec.dartTypeSource}, ${valSpec.dartTypeSource}>'
              '${isNullable ? '?' : ''}',
          typeKind: ContractFieldTypeKind.map,
          isNullable: isNullable,
          includeInDigest: includeInDigest,
          isIgnored: isIgnored,
          keyType: keySpec,
          elementType: valSpec,
        );
      }
    }

    // A field typed with a class the generator writes into the part
    // (`List<AppFailure>`) resolves to `InvalidType` while that part is still
    // being built, and `InvalidType`'s display name is literally `InvalidType`:
    // the referenced name is gone, so recovery would need source scraping, which
    // the constitution forbids. Such a field stays `object`.
    final ClassElement? classElement = element is ClassElement
        ? element
        : overrideName != null
        ? ContractExtractionHelpers._archetypeByName(library, overrideName)
        : element == null
        ? ContractExtractionHelpers._archetypeByName(library, nonNullDisplay)
        : null;

    if (classElement != null) {
      final nestedName = classElement.name ?? '';
      // A field may legitimately name the *generated* class (`List<AppFailure>`)
      // rather than the archetype (`$AppFailure`), which carries the annotation.
      // Resolve back to the annotated declaration so the element is sampled
      // concretely instead of degrading to `object`.
      final annotated =
          ContractExtractionHelpers._zorphyAnnotation(classElement) != null
          ? classElement
          : ContractExtractionHelpers._annotatedArchetypeFor(classElement) ??
                classElement;
      final nested = ContractExtractionHelpers._zorphyAnnotation(annotated);
      final isUnionField = nested?.kind == ZorphyArchetypeKind.union;
      final isCyclic = visited.contains(nestedName);
      if (nested != null && nestedName.isNotEmpty) {
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.nestedZorphy,
          isNullable: isNullable,
          includeInDigest: includeInDigest,
          isIgnored: isIgnored,
          // A self-referential field keeps its shape but not its expansion:
          // `nestedVariant: null` says "this record refers to itself", which the
          // sample builder reads as an empty collection rather than a
          // synthesized `[null]`.
          nestedVariant: isCyclic && !isUnionField
              ? null
              : _nestedVariant(
                  element: annotated,
                  annotation: nested,
                  sourceLibraryUri: sourceLibraryUri,
                  extraImports: extraImports,
                  visited: <String>{...visited, nestedName},
                ),
        );
      }
    }

    return spec(ContractFieldTypeKind.object);
  }

  /// The declared override for [ownerName].[fieldName], if any.
  ///
  /// An element spec (`failuresItem`) inherits its field's entry
  /// (`CompositeAbortFailure.failures`), so a consumer names the field once.
  String? _typeOverrideFor(String ownerName, String fieldName) {
    if (typeOverrides.isEmpty) return null;
    final base = fieldName.replaceFirst(RegExp(r'(Item|Key|Value)$'), '');
    for (final key in <String>[
      '$ownerName.$fieldName',
      '$ownerName.$base',
      fieldName,
      base,
    ]) {
      final override = typeOverrides[key];
      if (override != null && override.isNotEmpty) return override;
    }
    return null;
  }

  /// Every pointer `resolvePath` answers, nested records included.
  ///
  /// A nullable nested field IS a descent head (arrrrny/zorphy#1755): the
  /// resolvePath emitter emits arms for its sub-pointers with a null-safe
  /// lens, so the contract test asserts them too. (5.0.0 dropped these
  /// assertions, masking the emitter regression.) Cyclic references still do
  /// not expand (their `nestedVariant` is null).
  List<String> _pointerPaths(List<ZorphyContractFieldSpec> fields) {
    final pointers = <String>[];
    final seen = <String>{};
    void visit(List<ZorphyContractFieldSpec> current, String prefix) {
      for (final field in current) {
        final path = '$prefix/${field.wireKey}';
        if (seen.add(path)) pointers.add(path);
        final nested = field.nestedVariant;
        if (nested != null) visit(nested.fields, path);
      }
    }

    visit(fields, '');
    return List<String>.unmodifiable(pointers);
  }
}
