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

/// The concrete type name a v2 declaration generates (`$User` -> `User`).
String _generatedName(String declarationName) =>
    declarationName.startsWith(r'$')
    ? declarationName.substring(1)
    : declarationName;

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
  final typeParameters = <String>{
    for (final parameter
        in declaration.namePart.typeParameters?.typeParameters ??
            const <TypeParameter>[])
      parameter.name.lexeme,
  };
  for (final member in declaration.body.members) {
    if (member is FieldDeclaration) {
      for (final variable in member.fields.variables) {
        if (variable.name.lexeme != 'id') {
          continue;
        }
        final type = member.fields.type;
        if (_isTypeParameter(type, typeParameters)) return false;
        if (_isNullable(type, typedefs)) return false;
        return true;
      }
    } else if (member is MethodDeclaration &&
        member.isGetter &&
        member.name.lexeme == 'id') {
      final type = member.returnType;
      if (_isTypeParameter(type, typeParameters)) return false;
      if (_isNullable(type, typedefs)) return false;
      return true;
    }
  }
  return false;
}

/// Whether [type] annotates a NULLABLE type: it carries a `?`, or it names a
/// same-file typedef whose aliased type (transitively) does.
///
/// Imported typedefs are deliberately not resolved: the codemod works on
/// syntax only and has no element model, so an alias declared in this unit
/// is the whole resolvable scope (zorphy #966). A generic alias is expanded
/// with its use site's type arguments substituted for its parameters
/// (`typedef Nullable<T> = T?;` used as `Nullable<String>` is nullable), and
/// a malformed cyclic chain stops at [V3Codemod.maxAliasDepth] (zorphy #968).
bool _isNullable(TypeAnnotation? type, Map<String, _TypedefAlias> typedefs) {
  return _isNullableIn(type, typedefs, const <String, TypeAnnotation>{}, 0);
}

/// [V3Codemod.maxAliasDepth] bounds alias expansion: valid Dart rejects
/// cyclic typedefs, so a cycle here is malformed input that must not hang.
bool _isNullableIn(
  TypeAnnotation? type,
  Map<String, _TypedefAlias> typedefs,
  Map<String, TypeAnnotation> environment,
  int depth,
) {
  if (depth > V3Codemod.maxAliasDepth) return false;
  var current = type;
  while (current != null) {
    if (current.question != null) return true;
    if (current is! NamedType) return false;
    final name = current.name.lexeme;
    final arguments =
        current.typeArguments?.arguments ?? const <TypeAnnotation>[];
    if (arguments.isEmpty && environment.containsKey(name)) {
      current = environment[name];
    } else {
      final alias = typedefs[name];
      if (alias == null) return false;
      if (alias.parameters.isEmpty) {
        current = alias.body;
      } else {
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
        return _isNullableIn(alias.body, typedefs, substituted, depth + 1);
      }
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
/// denotes an `id` type. The map is threaded into [_isNullable] so a
/// nullable identity is recognised through its alias (zorphy #966).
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

/// Whether [type] is a BARE reference to one of [typeParameters] (e.g. `I`
/// in `class Foo<I>`), as opposed to a concrete type such as `String` or a
/// parameterized type such as `List<I>`.
bool _isTypeParameter(TypeAnnotation? type, Set<String> typeParameters) {
  return type is NamedType &&
      type.typeArguments == null &&
      typeParameters.contains(type.name.lexeme);
}

/// Type names generated by the v2 annotations declared in [unit].
Set<String> _zorphyTypes(CompilationUnit unit) {
  final types = <String>{};
  for (final declaration in unit.declarations) {
    if (declaration is! ClassDeclaration) continue;
    for (final meta in declaration.metadata) {
      final name = meta.name.name;
      if (name == 'Zorphy' || name == 'Zorphy2' || name == 'ZorphySealed') {
        types.add(_generatedName(declaration.namePart.typeName.lexeme));
      }
    }
  }
  return types;
}
