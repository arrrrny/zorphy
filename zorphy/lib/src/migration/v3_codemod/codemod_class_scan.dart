/// Class-level scanning: v2 markers, sealed sets and supertypes.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

/// Whether [declaration] carries a v2 zorphy annotation.
///
/// Matched by last segment so a prefixed spelling (`@z.Zorphy2`) counts
/// (issue #1460).
bool _hasV2Annotation(ClassDeclaration declaration) {
  for (final meta in declaration.metadata) {
    final name = _annotationName(meta);
    if (name == 'Zorphy' || name == 'Zorphy2' || name == 'ZorphySealed') {
      return true;
    }
  }
  return false;
}

/// Whether [name] is a locally declared `@ZorphySealed` class.
///
/// Every `@ZorphySealed` migrates to `@ZorphyUnion()`, which lowers to the
/// value archetype, so the class can never be an entity member even when it
/// declares a usable `id` (zorphy #968).
bool _isSealed(String name, Map<String, ClassDeclaration> classes) {
  final declaration = classes[name];
  if (declaration == null) return false;
  for (final meta in declaration.metadata) {
    if (_annotationName(meta) == 'ZorphySealed') return true;
  }
  return false;
}

/// Resolve [name] through a declaration in the CURRENT FILE first; only
/// consult the whole-tree root set / inheritance edges for parents that are
/// not declared locally. This keeps a same-named global entity from
/// overriding a local non-entity parent (#238), while [inheritanceEdges]
/// carries classification transitively through cross-file parents.
/// [seen] breaks cycles in malformed hierarchies.
bool _hasId(
  String name,
  Map<String, ClassDeclaration> classes,
  Set<String> knownEntityRoots,
  Map<String, List<String>> inheritanceEdges,
  Map<String, _TypedefAlias> typedefs,
  Set<String> seen,
) {
  if (!seen.add(name)) return false;

  final local = classes[name];
  if (local != null) {
    if (_declaresId(local, typedefs)) return true;
    for (final parent in _superTypeNames(local)) {
      if (_hasId(
        parent,
        classes,
        knownEntityRoots,
        inheritanceEdges,
        typedefs,
        seen,
      )) {
        return true;
      }
    }
    return false;
  }

  if (knownEntityRoots.contains(name)) return true;
  for (final parent in inheritanceEdges[name] ?? const <String>[]) {
    if (_hasId(
      parent,
      classes,
      knownEntityRoots,
      inheritanceEdges,
      typedefs,
      seen,
    )) {
      return true;
    }
  }
  return false;
}

/// Direct superclass / mixin / interface names of [declaration].
///
/// Covers every declaration that can subtype something: a class, a class
/// type alias (`class C = Base with M implements I;`), an enum and a mixin.
/// A mixin's `on` constraint is not a supertype edge and is not listed.
List<String> _superTypeNames(CompilationUnitMember declaration) {
  final names = <String>[];
  void addAll(Iterable<NamedType> types) {
    for (final type in types) {
      names.add(type.name.lexeme);
    }
  }

  if (declaration is ClassDeclaration) {
    final extendsClause = declaration.extendsClause;
    if (extendsClause != null) {
      names.add(extendsClause.superclass.name.lexeme);
    }
    final withClause = declaration.withClause;
    if (withClause != null) addAll(withClause.mixinTypes);
    final implementsClause = declaration.implementsClause;
    if (implementsClause != null) addAll(implementsClause.interfaces);
  } else if (declaration is ClassTypeAlias) {
    names.add(declaration.superclass.name.lexeme);
    addAll(declaration.withClause.mixinTypes);
    final implementsClause = declaration.implementsClause;
    if (implementsClause != null) addAll(implementsClause.interfaces);
  } else if (declaration is EnumDeclaration) {
    final withClause = declaration.withClause;
    if (withClause != null) addAll(withClause.mixinTypes);
    final implementsClause = declaration.implementsClause;
    if (implementsClause != null) addAll(implementsClause.interfaces);
  } else if (declaration is MixinDeclaration) {
    final implementsClause = declaration.implementsClause;
    if (implementsClause != null) addAll(implementsClause.interfaces);
  }
  return names;
}

/// [_superTypeNames] with every name expanded through the file's typedef
/// aliases, so `typedef ResponseAlias = Response; ... extends ResponseAlias`
/// matches `Response` (zorphy #1015 review).
List<String> _resolvedSuperTypeNames(
  CompilationUnitMember declaration,
  Map<String, _TypedefAlias> typedefs,
) {
  return [
    for (final name in _superTypeNames(declaration))
      ..._typedefTargets(name, typedefs, <String>{}),
  ];
}

/// The final target of [name]'s typedef alias chain, guarding cycles.
///
/// A generic alias (`typedef Alias<T> = ...`) is not expanded: substituting
/// its argument safely is out of scope, so the alias name itself is kept.
List<String> _typedefTargets(
  String name,
  Map<String, _TypedefAlias> typedefs,
  Set<String> seen,
) {
  if (!seen.add(name)) return const <String>[];
  final alias = typedefs[name];
  final body = alias?.body;
  if (alias == null || alias.parameters.isNotEmpty || body is! NamedType) {
    return [name];
  }
  return _typedefTargets(body.name.lexeme, typedefs, seen);
}
