/// Nullability and alias resolution.
///
/// Part of `v3_codemod.dart`; see the facade for the codemod.
part of '../v3_codemod.dart';

CompilationUnit? _parse(String source) {
  try {
    return parseString(content: source).unit;
  } on ArgumentError {
    // An unparseable file is left untouched — never edit blind.
    return null;
  }
}

/// The concrete type name a v2 declaration generates (`$User` -> `User`,
/// `$$PaymentMethod` -> `PaymentMethod`).
///
/// Every leading `$` is stripped, not just one (issue #1460): a `$$` name
/// must generate the bare `PaymentMethod`, or its `fromJson` migration,
/// subtype diagnostics and cross-file linking all miss it.
String _generatedName(String declarationName) =>
    declarationName.replaceAll(RegExp(r'^\$+'), '');

/// Every class declared in [unit], keyed by its declared name.
Map<String, ClassDeclaration> _classesIn(CompilationUnit unit) {
  final classes = <String, ClassDeclaration>{};
  for (final declaration in unit.declarations) {
    if (declaration is ClassDeclaration) {
      classes[declaration.namePart.typeName.lexeme] = declaration;
    }
  }
  return classes;
}

/// Whether [declaration] declares a USABLE `id` field or getter DIRECTLY
/// (not inherited). Used to build the whole-tree entity-root set.
///
/// A field/getter named `id` is NOT a usable identity when:
///  - its declared type is one of the class's own type parameters
///    (`class DeleteParams<I> { final I id; }`) — the v3 generator requires
///    a `String` or `int` principal key
///    (`HierarchyResolver._principalKeyProblem`), so such a class must
///    migrate to `@ZorphyValue()`, not
///    `@ZorphyEntity(principalKey: #id)` (zorphy #274); or
///  - its declared type is NULLABLE (`String? id`) — a principal key must be
///    non-nullable, so assigning one fails the next build with ZORPHY_E001
///    (zorphy #961). Nullability is resolved through the unit's own
///    [typedefs] too: `typedef Id = String?; Id get id;` is nullable even
///    though the declaration carries no literal `?` (zorphy #966).
bool _declaresId(
  ClassDeclaration declaration,
  Map<String, _TypedefAlias> typedefs,
) {
  // ZORPHY_E009: a generic class is never a principal-key entity (the v3
  // validator rejects `@ZorphyEntity` on a class with type parameters), so a
  // generic class with an `id` is a value, not an entity.
  if (declaration.namePart.typeParameters?.typeParameters.isNotEmpty ?? false) {
    return false;
  }
  for (final member in declaration.body.members) {
    final TypeAnnotation? idType;
    if (member is FieldDeclaration &&
        member.fields.variables.any(
          (variable) => variable.name.lexeme == 'id',
        )) {
      idType = member.fields.type;
    } else if (member is MethodDeclaration &&
        member.isGetter &&
        member.name.lexeme == 'id') {
      idType = member.returnType;
    } else {
      continue;
    }
    // ZORPHY_E001: a principal key must be a non-nullable `String` or `int`
    // (or a same-file typedef resolving to one). Any other type — `DateTime`,
    // a custom id type, ... — is not a usable identity and must not be
    // emitted as `@ZorphyEntity(principalKey: #id)`.
    if (idType == null) return false;
    if (!_isPrincipalKeyType(idType, typedefs)) return false;
    return true;
  }
  return false;
}

/// Whether [type] resolves, through same-file typedef aliases (with generic
/// type arguments substituted at the use site), to a non-nullable `String` or
/// `int`.
///
/// A nullable result, a type parameter, a concrete non-key type (`DateTime`, a
/// custom id type, `List<int>`, ...) or an unresolvable/imported type is not a
/// usable principal key (ZORPHY_E001, zorphy #961/#966), so the class must
/// migrate to `@ZorphyValue()`, not `@ZorphyEntity(principalKey: #id)`. A
/// generic alias is expanded with its use site's arguments substituted
/// (`typedef Identity<T> = T;` used as `Identity<String>` is the key
/// `String`; used as `Identity<String?>` it stays nullable and is not a key).
bool _isPrincipalKeyType(
  TypeAnnotation type,
  Map<String, _TypedefAlias> typedefs,
) {
  return _isPrincipalKeyIn(type, typedefs, const <String, TypeAnnotation>{}, 0);
}

bool _isPrincipalKeyIn(
  TypeAnnotation type,
  Map<String, _TypedefAlias> typedefs,
  Map<String, TypeAnnotation> environment,
  int depth,
) {
  if (depth > V3Codemod.maxAliasDepth) return false;
  TypeAnnotation? current = type;
  while (current != null) {
    if (current.question != null) return false; // nullable, not a key
    if (current is! NamedType) return false; // not a named type
    final name = current.name.lexeme;
    if (name == 'String' || name == 'int') return true; // concrete key
    final arguments =
        current.typeArguments?.arguments ?? const <TypeAnnotation>[];
    if (arguments.isEmpty && environment.containsKey(name)) {
      final bound = environment[name];
      if (bound == null) return false;
      current = bound;
      continue;
    }
    final alias = typedefs[name];
    if (alias == null) return false; // imported/unknown: not a plain key
    if (alias.parameters.isEmpty) {
      current = alias.body;
    } else {
      if (arguments.isEmpty) return false; // generic alias used bare
      final substituted = <String, TypeAnnotation>{...environment};
      for (
        var i = 0;
        i < alias.parameters.length && i < arguments.length;
        i++
      ) {
        substituted[alias.parameters[i]] = _resolveAlias(
          arguments[i],
          environment,
          0,
        );
      }
      return _isPrincipalKeyIn(alias.body, typedefs, substituted, depth + 1);
    }
    depth++;
    if (depth > V3Codemod.maxAliasDepth) return false;
  }
  return false;
}

/// [type] with bare references to [environment] parameters expanded, so a
/// substituted type argument never points back at the alias parameter it
/// replaces (`typedef Bar<T> = Foo<T>;` must pass Foo the OUTER `T`).
TypeAnnotation _resolveAlias(
  TypeAnnotation type,
  Map<String, TypeAnnotation> environment,
  int depth,
) {
  if (depth > V3Codemod.maxAliasDepth) return type;
  if (type is NamedType && type.typeArguments == null) {
    final bound = environment[type.name.lexeme];
    if (bound != null) return _resolveAlias(bound, environment, depth + 1);
  }
  return type;
}

/// The unit's top-level `typedef Name<Params> = Type;` aliases, keyed by
/// name.
///
/// Only the `=` form is collected; a function typedef (`typedef F();`) never
/// denotes an `id` type. The map is threaded into [_isPrincipalKeyType] so a
/// key type is recognised through its alias (zorphy #966).
Map<String, _TypedefAlias> _typedefsIn(CompilationUnit unit) {
  final typedefs = <String, _TypedefAlias>{};
  for (final declaration in unit.declarations) {
    if (declaration is GenericTypeAlias) {
      typedefs[declaration.name.lexeme] = _TypedefAlias([
        for (final parameter
            in declaration.typeParameters?.typeParameters ??
                const <TypeParameter>[])
          parameter.name.lexeme,
      ], declaration.type);
    }
  }
  return typedefs;
}

/// Type names generated by the v2 annotations declared in [unit].
Set<String> _zorphyTypes(CompilationUnit unit) {
  final types = <String>{};
  for (final declaration in unit.declarations) {
    if (declaration is! ClassDeclaration) continue;
    for (final meta in declaration.metadata) {
      // The prefixed spelling (`@z.Zorphy`) carries the import prefix in
      // `meta.name.name`; only the last segment names the annotation.
      final name = _annotationName(meta);
      if (name == 'Zorphy' || name == 'Zorphy2' || name == 'ZorphySealed') {
        types.add(_generatedName(declaration.namePart.typeName.lexeme));
      }
    }
  }
  return types;
}
