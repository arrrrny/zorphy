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
    final (typeName, isPathForm) = _annotationTypeOf(metadata);
    if (typeName == 'ZorphyEntity') isEntity = true;
    if (typeName != 'ZorphyIndex') continue;
    final arguments = metadata.arguments?.arguments ?? const <Argument>[];
    if (arguments.isEmpty) continue;
    final first = arguments.first;
    if (first is! Expression) continue;
    indexes.add(isPathForm ? _pathComponents(first) : _symbolComponents(first));
  }
  return isEntity ? indexes : null;
}

/// The annotation's type name and whether it is the `.path` constructor
/// (`@ZorphyIndex.path([...])`, issue #1275).
(String, bool) _annotationTypeOf(Annotation metadata) {
  // Source spelling covers every AST shape across analyzer versions:
  // `ZorphyIndex`, `z.ZorphyIndex`, `ZorphyIndex.path`, `z.ZorphyIndex.path`.
  // The form is read from the full annotation source, not `metadata.name`:
  // for a prefixed constructor `@z.ZorphyIndex.path`, the analyzer's
  // `metadata.name` spells only the type (`z.ZorphyIndex`) and drops the
  // `.path` constructor, which would misclassify a path index as a symbol
  // index. The annotation name never contains `(`, so the argument list's
  // first paren delimits it (issue #1453).
  final source = metadata.toSource().trimLeft();
  final nameSource = source.startsWith('@') ? source.substring(1) : source;
  final cutoff = nameSource.indexOf('(');
  final name = (cutoff == -1 ? nameSource : nameSource.substring(0, cutoff))
      .trim();
  final parts = name.split('.');
  if (parts.length >= 2 && parts.last == 'path') {
    return (parts[parts.length - 2], true);
  }
  return (parts.last, false);
}

/// The dot-separated path components of `@ZorphyIndex.path([...])`.
///
/// A non-literal entry or empty list is represented as `['']`, which the
/// index check reports as a malformed E007 instead of narrowing the index.
List<String> _pathComponents(Expression expression) {
  if (expression is! ListLiteral || expression.elements.isEmpty) {
    return const [''];
  }
  final paths = <String>[];
  for (final element in expression.elements) {
    paths.add(element is StringLiteral ? (element.stringValue ?? '') : '');
  }
  return paths;
}

/// The reason the nested getter path [component] is invalid on [entityName],
/// or `null` when it resolves (or the nested type lives in another library the
/// AST-only validator cannot see — the generator resolves that with the
/// analyzer).
String? _nestedPathProblem(
  String entityName,
  String component,
  Set<String> declared,
  List<ClassDeclaration> classes,
) {
  final segments = component.split('.');
  if (segments.any((segment) => segment.isEmpty)) {
    return 'has an empty path segment';
  }
  if (!declared.contains(segments.first)) {
    return 'the entity declares no field "${segments.first}"';
  }
  final entityOwner = _classNamed(classes, entityName);
  if (entityOwner == null) return null;
  var owner = entityOwner;
  for (var i = 1; i < segments.length; i++) {
    final typeName = _memberTypeName(owner, segments[i - 1]);
    if (typeName == null) return null;
    final valueOwner = _classNamed(classes, typeName);
    if (valueOwner == null) return null;
    if (!_hasArchetype(valueOwner, 'ZorphyValue')) {
      return 'passes through "${segments.sublist(0, i).join('.')}", which is '
          'not a @ZorphyValue type';
    }
    if (_memberTypeName(valueOwner, segments[i]) == null) {
      return 'the @ZorphyValue $typeName declares no getter "${segments[i]}"';
    }
    owner = valueOwner;
  }
  return null;
}

ClassDeclaration? _classNamed(List<ClassDeclaration> classes, String name) {
  final clean = name.replaceAll(r'$', '');
  for (final owner in classes) {
    final candidate = owner.namePart.typeName.lexeme.replaceAll(r'$', '');
    if (candidate == clean) return owner;
  }
  return null;
}

String? _memberTypeName(ClassDeclaration owner, String member) {
  for (final entry in owner.body.members) {
    if (entry is FieldDeclaration &&
        entry.fields.variables.any((v) => v.name.lexeme == member)) {
      return _baseTypeName(entry.fields.type?.toSource());
    }
    if (entry is MethodDeclaration &&
        entry.isGetter &&
        entry.name.lexeme == member) {
      return _baseTypeName(entry.returnType?.toSource());
    }
  }
  return null;
}

String? _baseTypeName(String? source) {
  if (source == null) return null;
  final clean = source.replaceAll('?', '').split('<').first.trim();
  return clean.split('.').last;
}

bool _hasArchetype(ClassDeclaration owner, String archetype) {
  for (final metadata in owner.metadata) {
    if (_annotationTypeOf(metadata).$1 == archetype) return true;
  }
  return false;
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
        if (element is Expression) ?nameOf(element),
    ];
  }
  final single = nameOf(expression);
  return single == null ? const [] : [single];
}

/// Fields compared with `equals` in [unit], as `(field, offset)` records,
/// scoped to [entityName]: either through `<Entity>Fields.<field>` or a bare
/// field identifier the entity declares.
List<(String, int)> _equalityQueries(CompilationUnit unit, String entityName) {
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
