/// The tree-wide scans the codemod drives: Zorphy type discovery, entity
/// roots, inheritance edges, archetype facts, subtype diagnostics.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod. These were
/// static members of `V3Codemod` until that file crossed the module ceiling
/// (#1026). The bodies live here as library-private functions, reaching the
/// class's remaining static helpers through `V3Codemod.`; the class keeps a
/// one-line forwarder for each, so the public call shape
/// (`V3Codemod.zorphyTypesIn(...)`) is unchanged.
part of '../v3_codemod.dart';

/// The zorphy-generated type names declared in [source].
///
/// A v2 annotation on `$Foo` generates the concrete type `Foo`. Used by the
/// CLI's first pass to scope codec rewrites across a whole tree; an
/// unparseable file contributes no types.
Set<String> _zorphyTypesIn(String source) {
  final unit = _parse(source);
  return unit == null ? <String>{} : _zorphyTypes(unit);
}

/// Names of classes in [source] that declare an `id` field/getter DIRECTLY.
///
/// The CLI unions these across the whole tree into
/// [V3Codemod.knownEntityRoots] so a class that inherits `id` from a parent
/// in another file is still classified as an entity (#235 Case 2). An
/// unparseable file contributes no roots.
Set<String> _entityRootsIn(String source) {
  final unit = _parse(source);
  if (unit == null) return <String>{};
  final typedefs = _typedefsIn(unit);
  final roots = <String>{};
  for (final declaration in unit.declarations) {
    if (declaration is! ClassDeclaration) continue;
    if (_declaresId(declaration, typedefs)) {
      roots.add(declaration.namePart.typeName.lexeme);
    }
  }
  return roots;
}

/// Direct superclass / mixin / interface names for each class in [source].
///
/// The CLI unions these across the whole tree into
/// [V3Codemod.inheritanceEdges] so a class inheriting `id` through a parent
/// in another file is still classified as an entity (#238). An unparseable
/// file contributes no edges.
Map<String, List<String>> _inheritanceEdgesIn(String source) {
  final unit = _parse(source);
  if (unit == null) return <String, List<String>>{};
  final edges = <String, List<String>>{};
  for (final declaration in unit.declarations) {
    if (declaration is ClassDeclaration) {
      edges[declaration.namePart.typeName.lexeme] = _superTypeNames(
        declaration,
      );
    }
  }
  return edges;
}

/// The zorphy-generated type names declared in [source], for subtype
/// detection: a v2 annotation (`$Response` -> `Response`) AND a v3
/// archetype (`@ZorphyValue()` on `$Response` -> `Response`), so a tree
/// that was already migrated is still covered (zorphy #1014).
///
/// Bare names only: the caller unions the sets tree-wide, so an unrelated
/// same-named class in another library is not distinguished here.
/// `MigrateV3Runner` scopes the union with [archetypeFactsIn] before it
/// warns; [inheritanceEdgesIn] carries the same bare-name caveat.
///
/// An unparseable file contributes no types.
Set<String> _generatedArchetypeTypesIn(String source) {
  final unit = _parse(source);
  if (unit == null) return <String>{};
  final types = <String>{};
  for (final declaration in unit.declarations) {
    final name = _typeNameOf(declaration);
    if (name == null) continue;
    if (!_hasArchetypeAnnotation(declaration)) continue;
    types.add(_generatedName(name));
  }
  return types;
}

/// The tree-wide facts of [source] that subtype-warning scoping needs.
///
/// An unparseable file contributes empty facts.
ArchetypeFacts _archetypeFactsIn(String source) {
  final unit = _parse(source);
  if (unit == null) return const ArchetypeFacts();
  final typedefs = _typedefsIn(unit);
  final generated = <String>{};
  final intents = <String>{};
  final declared = <String>{};
  final annotatedSupers = <String>{};
  for (final declaration in unit.declarations) {
    final name = _typeNameOf(declaration);
    if (name == null) continue;
    declared.add(name);
    if (!_hasArchetypeAnnotation(declaration)) continue;
    final generatedName = _generatedName(name);
    generated.add(generatedName);
    declared.add(generatedName);
    if (_hasAnnotation(declaration, 'ZorphyIntent')) {
      intents.add(generatedName);
    }
    annotatedSupers.addAll(
      _resolvedSuperTypeNames(declaration, typedefs).map(_generatedName),
    );
  }
  return ArchetypeFacts(
    generatedTypes: generated,
    intentTypes: intents,
    declaredTypes: declared,
    annotatedSuperTypes: annotatedSupers,
    importedUris: _importedUris(unit),
    partUris: _partUris(unit),
  );
}

/// Warnings for every type in [source] that subtypes one of
/// [generatedTypes] without carrying an archetype of its own.
///
/// The string form of [subtypeDiagnosticsIn], kept for callers that only
/// print: same messages, same order.
List<String> _subtypeWarningsIn(String source, Set<String> generatedTypes) => [
  for (final diagnostic in V3Codemod.subtypeDiagnosticsIn(
    source,
    generatedTypes,
  ))
    diagnostic.message,
];

/// Structured findings for every type in [source] that subtypes one of
/// [generatedTypes] without carrying an archetype of its own.
///
/// v3 emits a generated archetype as a `final` leaf or a `sealed` root /
/// intermediate, so a v2-legal `class StreamedResponse extends Response`
/// may no longer compile after migration
/// (`subtype_of_base_or_final_is_not_base_final_or_sealed`). The migration
/// cannot rewrite the subtype safely, so it must at least name it instead of
/// leaving a silent compile error (zorphy #1014).
///
/// A subtype that carries an archetype annotation is a zorphy hierarchy
/// member (the v3 generator links annotated hierarchies), not a warning.
/// Class type aliases, enums and mixins are inspected as well as classes,
/// and a supertype written through a typedef alias is resolved to its
/// target. [generatedTypes] is the caller's scoped set (see
/// [archetypeFactsIn]).
List<SubtypeDiagnostic> _subtypeDiagnosticsIn(
  String source,
  Set<String> generatedTypes,
) {
  final unit = _parse(source);
  if (unit == null) return const <SubtypeDiagnostic>[];
  final typedefs = _typedefsIn(unit);
  final diagnostics = <SubtypeDiagnostic>[];
  for (final declaration in unit.declarations) {
    final name = _typeNameOf(declaration);
    if (name == null) continue;
    if (_hasArchetypeAnnotation(declaration)) continue;
    for (final supertype in _resolvedSuperTypeNames(declaration, typedefs)) {
      if (!generatedTypes.contains(supertype)) continue;
      final location = _lineColumnOf(source, declaration.offset);
      diagnostics.add(
        SubtypeDiagnostic(
          typeName: name,
          supertype: supertype,
          offset: declaration.offset,
          line: location.line,
          column: location.column,
        ),
      );
    }
  }
  return diagnostics;
}

/// One type that subtypes a generated archetype without an archetype of its
/// own (zorphy #1014).
///
/// The codemod does not rewrite it: whether the subtype should become a
/// hierarchy member (its own archetype annotation) or stop extending the
/// archetype is a design decision only the author can make. The diagnostic
/// carries everything needed to make it: the location, the message and the
/// two safe remediations.
class SubtypeDiagnostic {
  /// The subtype's declared name.
  final String typeName;

  /// The generated archetype it subtypes.
  final String supertype;

  /// Character offset of the declaration in its source.
  final int offset;

  /// 1-based line of the declaration.
  final int line;

  /// 1-based column of the declaration.
  final int column;

  const SubtypeDiagnostic({
    required this.typeName,
    required this.supertype,
    required this.offset,
    required this.line,
    required this.column,
  });

  /// The one-line description of the compile error this will become.
  String get message =>
      '$typeName is a subtype of generated archetype $supertype '
      '(v3 emits it as a final or sealed class)';

  /// The safe fixes, neither of which the codemod can choose for the author.
  String get remediation =>
      'annotate $typeName with its own zorphy archetype to join the '
      'hierarchy, or stop extending $supertype';

  @override
  String toString() => '$message at $line:$column ($remediation)';
}
