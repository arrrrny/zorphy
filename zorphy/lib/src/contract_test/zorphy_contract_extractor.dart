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
  const ZorphyContractExtractor();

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

    return ZorphyContractSpec(
      sourceLibraryUri: sourceLibraryUri,
      archetypeName: _concreteName(rawName),
      kind: annotation.kind,
      discriminatorKey: discriminatorKey,
      extraImports: _sortedImports(extraImports, sourceLibraryUri),
      variants: <ZorphyContractVariantSpec>[
        _variant(
          element: element,
          concreteClassName: _concreteName(rawName),
          sourceLibraryUri: sourceLibraryUri,
          extraImports: extraImports,
          visited: <String>{rawName},
        ),
      ],
    );
  }

  List<ZorphyContractVariantSpec> _unionVariants({
    required ClassElement union,
    required DartObject? annotation,
    required String sourceLibraryUri,
    required Set<String> extraImports,
  }) {
    final unionName = union.name ?? '';
    final members = <ClassElement>[];
    final seen = <String>{};

    // Declared `explicitSubTypes:` first (subtypes in another library), then the
    // in-library implementers the generator infers from the sealed graph.
    for (final type in <DartType>[
      ..._typeListField(annotation, 'explicitSubTypes'),
      ..._typeListField(annotation, 'subTypes'),
    ]) {
      final element = type.element;
      if (element is ClassElement && seen.add(element.name ?? '')) {
        members.add(element);
      }
    }
    for (final candidate in union.library.classes) {
      final name = candidate.name ?? '';
      if (name.isEmpty || name == unionName || !name.startsWith(r'$')) continue;
      final implementsUnion = candidate.allSupertypes.any(
        (InterfaceType supertype) => supertype.element == union,
      );
      if (implementsUnion && seen.add(name)) members.add(candidate);
    }

    return List<ZorphyContractVariantSpec>.unmodifiable(
      <ZorphyContractVariantSpec>[
        for (final member in members)
          _variant(
            element: member,
            concreteClassName: _concreteName(member.name ?? ''),
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: <String>{unionName, member.name ?? ''},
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
    required String sourceLibraryUri,
    required Set<String> extraImports,
    required Set<String> visited,
  }) {
    final isNullable = dartType.nullabilitySuffix == NullabilitySuffix.question;
    final display = _rewriteArchetype(dartType.getDisplayString());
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
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.list,
          isNullable: isNullable,
          elementType: _fieldSpec(
            name: '${name}Item',
            wireKey: '${wireKey}Item',
            dartType: args.first,
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
          ),
        );
      }
      if (dartType.isDartCoreSet && args.isNotEmpty) {
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.set,
          isNullable: isNullable,
          elementType: _fieldSpec(
            name: '${name}Item',
            wireKey: '${wireKey}Item',
            dartType: args.first,
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
          ),
        );
      }
      if (dartType.isDartCoreMap && args.length >= 2) {
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.map,
          isNullable: isNullable,
          keyType: _fieldSpec(
            name: '${name}Key',
            wireKey: '${wireKey}Key',
            dartType: args[0],
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
          ),
          elementType: _fieldSpec(
            name: '${name}Value',
            wireKey: '${wireKey}Value',
            dartType: args[1],
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: visited,
          ),
        );
      }
    }

    if (element is ClassElement) {
      final nestedName = element.name ?? '';
      final nested = _zorphyAnnotation(element);
      if (nested != null &&
          nestedName.isNotEmpty &&
          !visited.contains(nestedName)) {
        return ZorphyContractFieldSpec(
          name: name,
          wireKey: wireKey,
          dartTypeSource: display,
          typeKind: ContractFieldTypeKind.nestedZorphy,
          isNullable: isNullable,
          nestedVariant: _variant(
            element: element,
            concreteClassName: _concreteName(nestedName),
            sourceLibraryUri: sourceLibraryUri,
            extraImports: extraImports,
            visited: <String>{...visited, nestedName},
          ),
        );
      }
    }

    return spec(ContractFieldTypeKind.object);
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

  String _wireKey(GetterElement getter, String fallback) {
    for (final annotation in getter.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      if (constant == null) continue;
      final wire =
          _stringField(constant, 'wireName') ?? _stringField(constant, 'name');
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
