/// Index and principal-key component helpers.
///
/// Part of `project_validator.dart`; see the facade for the validator.
part of '../project_validator.dart';

/// `@ZorphyIndex` declarations of [declaration], or `null` when the class
/// is not an `@ZorphyEntity` (the only archetype that carries indexes).
///
/// Each entry is the ordered component list of one annotation; a malformed
/// component is dropped rather than stringified, exactly as the generator's
/// own annotation reader lowers it (issue #996).
List<List<String>>? _indexComponentsOf(ClassDeclaration declaration) {
  var isEntity = false;
  final indexes = <List<String>>[];
  for (final metadata in declaration.metadata) {
    final decorator = metadata.name;
    final typeName = decorator is PrefixedIdentifier
        ? decorator.identifier.name
        : decorator.name;
    if (typeName == 'ZorphyEntity') isEntity = true;
    if (typeName != 'ZorphyIndex') continue;
    final arguments = metadata.arguments?.arguments ?? const <Argument>[];
    if (arguments.isEmpty) continue;
    final first = arguments.first;
    if (first is! Expression) continue;
    indexes.add(_symbolComponents(first));
  }
  return isEntity ? indexes : null;
}

/// The principal-key components a `@ZorphyEntity` declares, both shapes.
List<String> _principalKeyComponentsOf(ClassDeclaration declaration) {
  for (final metadata in declaration.metadata) {
    final decorator = metadata.name;
    final typeName = decorator is PrefixedIdentifier
        ? decorator.identifier.name
        : decorator.name;
    if (typeName != 'ZorphyEntity') continue;
    for (final argument
        in metadata.arguments?.arguments ?? const <Expression>[]) {
      if (argument is! NamedArgument) continue;
      if (argument.name.lexeme != 'principalKey') continue;
      return _symbolComponents(argument.argumentExpression);
    }
  }
  return const [];
}

/// A `#field` symbol or an ordered `[#a, #b]` list as component names.
List<String> _symbolComponents(Expression expression) {
  String? nameOf(Expression node) {
    if (node is! SymbolLiteral) return null;
    final source = node.toSource().trim();
    return source.startsWith('#') ? source.substring(1) : source;
  }

  if (expression is ListLiteral) {
    return [
      for (final element in expression.elements)
        if (element is Expression)
          if (nameOf(element) case final name?) name,
    ];
  }
  final single = nameOf(expression);
  return single == null ? const [] : [single];
}

/// Fields compared with `equals` in [unit], as `(field, offset)` records,
/// scoped to [entityName]: either through `<Entity>Fields.<field>` or a bare
/// field identifier the entity declares.
List<(String, int)> _equalityQueries(
  CompilationUnit unit,
  String entityName,
) {
  final found = <(String, int)>[];
  final localNames = _localNames(unit);
  String? fieldOf(Expression target) {
    if (target is PrefixedIdentifier) {
      return target.prefix.name == '${entityName}Fields'
          ? target.identifier.name
          : null;
    }
    if (target is PropertyAccess) {
      final inner = target.target;
      if (inner is PrefixedIdentifier &&
          inner.prefix.name == '${entityName}Fields') {
        return target.propertyName.name;
      }
      return null;
    }
    if (target is SimpleIdentifier) {
      // A local (parameter or local variable) shadows a same-named entity
      // field: `helper(Comparator price) { price.equals(10); }` is not a
      // query on `Listing.price`. Over-approximating the local set only
      // ever drops a warning, never invents one.
      return localNames.contains(target.name) ? null : target.name;
    }
    return null;
  }

  void walk(AstNode node) {
    if (node is MethodInvocation &&
        node.methodName.name == 'equals' &&
        node.target != null) {
      final field = fieldOf(node.target!);
      if (field != null) found.add((field, node.offset));
    }
    for (final child in node.childEntities) {
      if (child is AstNode) walk(child);
    }
  }

  walk(unit);
  return found;
}

/// Every name bound locally in [unit] — function/method parameters and local
/// variables (not fields). Used to keep a bare `x.equals(...)` receiver from
/// being mistaken for an entity field `x`.
Set<String> _localNames(CompilationUnit unit) {
  final names = <String>{};
  void walk(AstNode node) {
    if (node is VariableDeclaration) {
      final list = node.parent;
      final owner = list?.parent;
      if (list is VariableDeclarationList &&
          owner is! FieldDeclaration &&
          owner is! TopLevelVariableDeclaration) {
        names.add(node.name.lexeme);
      }
    } else if (node is FormalParameterList) {
      for (final parameter in node.parameters) {
        final name = parameter.name;
        if (name != null) names.add(name.lexeme);
      }
    } else if (node is CatchClause) {
      final parameter = node.exceptionParameter;
      if (parameter != null) names.add(parameter.name.lexeme);
    }
    for (final child in node.childEntities) {
      if (child is AstNode) walk(child);
    }
  }

  walk(unit);
  return names;
}
