part of 'zorphy_contract_extractor.dart';

class ContractExtractionHelpers {
  /// The archetype declaration for a bare generated-class [name], when the
  /// analyzer could not resolve it (the part is a build output).
  static ClassElement? _archetypeByName(LibraryElement library, String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains(RegExp(r'[<>,?]'))) return null;
    // The primary fragment is one of `library.fragments`, so this also sees
    // main-library declarations while still covering part files.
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
  static ClassElement? _annotatedArchetypeFor(ClassElement element) {
    final name = element.name ?? '';
    if (name.isEmpty) return null;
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

  static _ArchetypeAnnotation? _zorphyAnnotation(ClassElement element) {
    for (final annotation in element.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      final typeName = constant?.type?.element?.name ?? '';
      if (!ZorphyContractExtractor._archetypeAnnotations.contains(typeName)) {
        continue;
      }
      return _ArchetypeAnnotation(
        kind: switch (typeName) {
          'ZorphyUnion' => ZorphyArchetypeKind.union,
          'ZorphyEntity' => ZorphyArchetypeKind.entity,
          'ZorphyState' => ZorphyArchetypeKind.state,
          'ZorphyIntent' => ZorphyArchetypeKind.intent,
          _ => ZorphyArchetypeKind.value,
        },
        constant: constant,
      );
    }
    return null;
  }

  /// The wire key [getter] serializes as.
  ///
  /// Checks `@ZorphyField(wireName:)` first (matching `HierarchyResolver`
  /// precedence), then json_serializable's `@JsonKey(name:)`, then [fallback].
  static String _wireKey(GetterElement getter, String fallback) {
    String? jsonKeyFallback;
    for (final annotation in getter.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      if (constant == null) continue;
      final typeName = constant.type?.element?.name;
      if (typeName == 'ZorphyField') {
        final wire = _stringField(constant, 'wireName');
        if (wire != null && wire.isNotEmpty) return wire;
      } else if (typeName == 'JsonKey' && jsonKeyFallback == null) {
        final wire = _stringField(constant, 'name');
        if (wire != null && wire.isNotEmpty) jsonKeyFallback = wire;
      }
    }
    return jsonKeyFallback ?? fallback;
  }

  static void _recordImport(
    DartType dartType,
    String sourceLibraryUri,
    Set<String> extraImports,
  ) {
    final library = dartType.element?.library;
    if (library != null && !library.isDartCore) {
      extraImports.add(library.uri.toString());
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

  static final RegExp _leadingDollars = RegExp(r'^\$+');

  static String _concreteName(String archetypeName) =>
      archetypeName.replaceFirst(_leadingDollars, '');

  /// `List<$ZfaTaskCheckpoint>` -> `List<ZfaTaskCheckpoint>`.
  static String _rewriteArchetype(String display) =>
      display.replaceAll(r'$', '');

  /// A boolean annotation field, or `null` when absent/null.
  static bool? _boolField(DartObject? object, String name) {
    if (object == null) return null;
    final field = object.getField(name);
    if (field == null || field.isNull) return null;
    return field.toBoolValue();
  }

  /// The digest/wire flags declared on a field's `@ZorphyField` annotation,
  /// defaulting to "digests and on the wire" (zorphy#1273).
  ///
  /// Mirrors `ZorphyFieldIr.isIgnored`/`includeInDigest` so the contract spec
  /// can filter the intent digest map the way the generated
  /// `intentDigest()` does (PR #1472 finding).
  static ({bool includeInDigest, bool isIgnored}) _digestFlags(
    GetterElement getter,
  ) {
    var includeInDigest = true;
    var isIgnored = false;
    for (final annotation in getter.metadata.annotations) {
      final constant = annotation.computeConstantValue();
      if (constant == null) continue;
      if (constant.type?.element?.name != 'ZorphyField') continue;
      final ignore = _boolField(constant, 'ignore');
      if (ignore != null) isIgnored = ignore;
      final inDigest = _boolField(constant, 'includeInDigest');
      if (inDigest != null) includeInDigest = inDigest;
    }
    return (includeInDigest: includeInDigest, isIgnored: isIgnored);
  }

  /// A `Symbol`/`List<Symbol>` annotation field as field names
  /// (`#target` -> `['target']`), mirroring the parser's `_readSymbolFields`
  /// (issues #843/#1273). Non-symbol entries are dropped.
  static List<String> _symbolFieldNames(DartObject? object, String name) {
    final entries = object?.getField(name)?.toListValue();
    if (entries == null) return const <String>[];
    final names = <String>[];
    for (final entry in entries) {
      if (entry.isNull || !(entry.type?.isDartCoreSymbol ?? false)) continue;
      final symbolName = entry.toSymbolValue();
      if (symbolName != null) names.add(symbolName);
    }
    return List.unmodifiable(names);
  }
}

@immutable
final class _ArchetypeAnnotation {
  final ZorphyArchetypeKind kind;
  final DartObject? constant;

  const _ArchetypeAnnotation({required this.kind, required this.constant});
}
