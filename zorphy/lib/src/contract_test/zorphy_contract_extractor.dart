import 'package:analyzer/dart/constant/value.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:meta/meta.dart';

import 'zorphy_contract_spec.dart';

/// Extracts [ZorphyContractSpec] descriptors from resolved libraries carrying
/// `@ZorphyValue`, `@ZorphyEntity` or `@ZorphyUnion`.
///
/// Strictly typed throughout: every traversal is over `ClassElement`,
/// `GetterElement`, `DartType` or `DartObject` — no `dynamic`, which the
/// consumers' `ZFA001` gate rejects.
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
    final annotation = _zorphyAnnotation(element);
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
        _stringField(annotation.constant, 'discriminator') ??
        _stringField(annotation.constant, 'discriminatorKey') ??
        'kind';

    if (annotation.kind == ZorphyArchetypeKind.union) {
      return ZorphyContractSpec(
        sourceLibraryUri: sourceLibraryUri,
        archetypeName: _concreteName(rawName),
        kind: ZorphyArchetypeKind.union,
        discriminatorKey: discriminatorKey,
        extraImports: _sortedImports(extraImports, sourceLibraryUri),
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
      concreteClassName: _concreteName(rawName),
      sourceLibraryUri: sourceLibraryUri,
      extraImports: extraImports,
      visited: <String>{rawName},
    );
    return ZorphyContractSpec(
      sourceLibraryUri: sourceLibraryUri,
      archetypeName: _concreteName(rawName),
      kind: annotation.kind,
      discriminatorKey: discriminatorKey,
      extraImports: _sortedImports(extraImports, sourceLibraryUri),
      variants: <ZorphyContractVariantSpec>[variant],
    );
  }

  /// The concrete members of [union], declared `explicitSubTypes:` first, then
  /// the in-library implementers the generator infers from the sealed graph.
  List<ClassElement> _unionMembers({
    required ClassElement union,
    required DartObject? annotation,
  }) {
    final unionName = union.name ?? '';
    final members = <ClassElement>[];
    final seen = <String>{};

    for (final type in <DartType>[
      ..._typeListField(annotation, 'explicitSubTypes'),
      ..._typeListField(annotation, 'subTypes'),
    ]) {
      final element = type.element;
      if (element is ClassElement &&
          element.typeParameters.isEmpty &&
          seen.add(element.name ?? '')) {
        members.add(element);
      }
    }
    for (final candidate in union.library.classes) {
      final name = candidate.name ?? '';
      if (name.isEmpty ||
          name == unionName ||
          !name.startsWith(r'$') ||
          candidate.typeParameters.isNotEmpty) {
        continue;
      }
      final implementsUnion = candidate.allSupertypes.any(
        (InterfaceType supertype) => supertype.element == union,
      );
      if (implementsUnion && seen.add(name)) members.add(candidate);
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
            concreteClassName: _concreteName(member.name ?? ''),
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
        if (!getter.isAbstract && getter.variable.isOriginGetterSetter)
          continue;
        final name = getter.name;
        if (name == null ||
            name.isEmpty ||
            name == 'hashCode' ||
            name == 'runtimeType' ||
            !seen.add(name)) {
          continue;
        }
        specs.add(
          _fieldSpec(
            name: name,
            wireKey: _wireKey(getter, name),
            // `GetterElement.type` is the getter's *function* type
            // (`String Function()`), not the property's type.
            dartType: getter.returnType,
            ownerName: ownerName,
            library: owner.library,
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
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
    final rawDisplay = _rewriteArchetype(dartType.getDisplayString());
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
    _recordImport(dartType, sourceLibraryUri, extraImports);

    ZorphyContractFieldSpec spec(ContractFieldTypeKind kind) =>
        ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: kind,
          isNullable: isNullable,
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
    }

    final element = dartType.element;
    if (element is EnumElement) {
      return ZorphyContractFieldSpec(
        name: name,
        wireKey: wireKey,
        dartTypeSource: display,
        typeKind: ContractFieldTypeKind.enumType,
        isNullable: isNullable,
        enumValues: <String>[
          for (final constant in element.constants)
            if ((constant.name ?? '').isNotEmpty) constant.name!,
        ],
      );
    }

    if (dartType is ParameterizedType) {
      final args = dartType.typeArguments;
      if (dartType.isDartCoreList && args.isNotEmpty) {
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
          elementType: elemSpec,
        );
      }
      if (dartType.isDartCoreSet && args.isNotEmpty) {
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
          elementType: elemSpec,
        );
      }
      if (dartType.isDartCoreMap && args.length >= 2) {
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
        ? _archetypeByName(library, overrideName)
        : element == null
        ? _archetypeByName(library, nonNullDisplay)
        : null;

    if (classElement != null) {
      final nestedName = classElement.name ?? '';
      // A field may legitimately name the *generated* class (`List<AppFailure>`)
      // rather than the archetype (`$AppFailure`), which carries the annotation.
      // Resolve back to the annotated declaration so the element is sampled
      // concretely instead of degrading to `object`.
      final annotated = _zorphyAnnotation(classElement) != null
          ? classElement
          : _annotatedArchetypeFor(classElement) ?? classElement;
      final nested = _zorphyAnnotation(annotated);
      final isUnionField = nested?.kind == ZorphyArchetypeKind.union;
      final isCyclic = visited.contains(nestedName);
      if (nested != null && nestedName.isNotEmpty) {
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.nestedZorphy,
          isNullable: isNullable,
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

  /// The archetype declaration for a bare generated-class [name], when the
  /// analyzer could not resolve it (the part is a build output).
  ClassElement? _archetypeByName(LibraryElement library, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed.contains(RegExp(r'[<>,?]'))) return null;
    for (final candidate in library.classes) {
      if (candidate.name == '\$$trimmed' &&
          _zorphyAnnotation(candidate) != null) {
        return candidate;
      }
    }
    for (final fragment in library.fragments) {
      for (final classFragment in fragment.classes) {
        final candidate = classFragment.element;
        if (candidate.name == '\$$trimmed' &&
            _zorphyAnnotation(candidate) != null) {
          return candidate;
        }
      }
    }
    return null;
  }

  /// The annotated archetype that generates [element], when [element] names the
  /// generated class (`AppFailure`) instead of the declaration (`$AppFailure`).
  ///
  /// Scans the library and each of its fragments: an archetype declared in the
  /// library and one generated into a part of it are the same library element,
  /// but a lookup restricted to the primary fragment misses part declarations.
  ClassElement? _annotatedArchetypeFor(ClassElement element) {
    final name = element.name;
    if (name == null || name.isEmpty) return null;
    final archetypeName = '\$$name';
    bool matches(ClassElement candidate) =>
        candidate.name == archetypeName && _zorphyAnnotation(candidate) != null;

    for (final candidate in element.library.classes) {
      if (matches(candidate)) return candidate;
    }
    for (final fragment in element.library.fragments) {
      for (final classFragment in fragment.classes) {
        if (matches(classFragment.element)) return classFragment.element;
      }
    }
    return null;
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
        if (name.isEmpty || visited.contains(name)) continue;
        return _variant(
          element: member,
          concreteClassName: _concreteName(name),
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: <String>{...visited, name},
        );
      }
      return null;
    }
    return _variant(
      element: element,
      concreteClassName: _concreteName(element.name ?? ''),
      sourceLibraryUri: sourceLibraryUri,
      extraImports: extraImports,
      visited: visited,
    );
  }

  /// Every pointer `resolvePath` answers, nested records included.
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

  _ArchetypeAnnotation? _zorphyAnnotation(ClassElement element) {
    for (final annotation in element.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      final typeName = constant?.type?.element?.name ?? '';
      if (!_archetypeAnnotations.contains(typeName)) continue;
      return _ArchetypeAnnotation(
        kind: switch (typeName) {
          'ZorphyUnion' => ZorphyArchetypeKind.union,
          'ZorphyEntity' => ZorphyArchetypeKind.entity,
          _ => ZorphyArchetypeKind.value,
        },
        constant: constant,
      );
    }
    return null;
  }

  /// The wire key [getter] serializes as.
  ///
  /// The v3 wire key IS the field name; `package:zorphy_annotation`'s
  /// `ZorphyField` is a runtime descriptor, never an annotation, so
  /// json_serializable's `JsonKey` is the one annotation that can rename a key.
  String _wireKey(GetterElement getter, String fallback) {
    for (final annotation in getter.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      if (constant == null) continue;
      if (constant.type?.element?.name != 'JsonKey') continue;
      final wire = _stringField(constant, 'name');
      if (wire != null && wire.isNotEmpty) return wire;
    }
    return fallback;
  }

  void _recordImport(
    DartType dartType,
    String sourceLibraryUri,
    Set<String> extraImports,
  ) {
    final library = dartType.element?.library;
    if (library != null && !library.isDartCore) {
      final uri = library.uri.toString();
      if (uri != sourceLibraryUri && uri.isNotEmpty) extraImports.add(uri);
    }
    if (dartType is ParameterizedType) {
      for (final arg in dartType.typeArguments) {
        _recordImport(arg, sourceLibraryUri, extraImports);
      }
    }
  }

  static List<String> _sortedImports(
    Set<String> imports,
    String sourceLibraryUri,
  ) {
    final sorted =
        imports
            .where((uri) => uri != sourceLibraryUri && uri != 'dart:core')
            .toList(growable: false)
          ..sort();
    return List<String>.unmodifiable(sorted);
  }

  static String? _stringField(DartObject? object, String name) {
    if (object == null) return null;
    final field = object.getField(name);
    if (field == null || field.isNull) return null;
    return field.toStringValue();
  }

  static List<DartType> _typeListField(DartObject? object, String name) {
    if (object == null) return const <DartType>[];
    final list = object.getField(name)?.toListValue();
    if (list == null) return const <DartType>[];
    return <DartType>[
      for (final entry in list)
        if (entry.toTypeValue() case final DartType type) type,
    ];
  }

  static String _concreteName(String archetypeName) =>
      archetypeName.startsWith(r'$')
      ? archetypeName.substring(1)
      : archetypeName;

  /// `List<$ZfaTaskCheckpoint>` -> `List<ZfaTaskCheckpoint>`.
  static String _rewriteArchetype(String display) =>
      display.replaceAll(r'$', '');
}

@immutable
final class _ArchetypeAnnotation {
  final ZorphyArchetypeKind kind;
  final DartObject? constant;

  const _ArchetypeAnnotation({required this.kind, required this.constant});
}
