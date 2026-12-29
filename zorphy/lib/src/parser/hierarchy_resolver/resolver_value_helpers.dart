/// Small type and value predicates behind the intent-encodability verdict:
/// the recursive payload-field check, the collection/entity shape tests and
/// the analyzer-name helpers they share.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// The verdict for a `@ZorphyValue` payload whose EFFECTIVE fields must each
/// be encodable: a nested `Duration`/`Set`/unwireable value would `toWire()`
/// as a raw object `jsonEncode` cannot serialize and `fromWire` could not
/// reconstruct (issue #606 review). The generated payload carries the whole
/// hierarchy (ancestor fields included, nearest override wins), so validating
/// only the element's own fields would accept a value whose INHERITED field
/// has no wire form (arrrrny/zorphy#1282 review). Recurses with a cycle guard
/// so a self-referential value type terminates.
({bool encodable, bool entity}) _encodableValueFields(
  ClassElement element, {
  LibraryElement? currentLibrary,
  required Set<String> visited,
}) {
  final key = _qualifiedName(element);
  if (visited.contains(key)) return (encodable: true, entity: false);
  final next = {...visited, key};
  final seen = <String>{};
  // `allSupertypes` is ordered nearest-first, so the first declaration of a
  // name is the one the payload keeps. Only archetype ancestors are payload:
  // the walk mirrors the generator's `[node, ...node.superTypes]`, and a
  // plain supertype (Object above all, whose `runtimeType` is not wireable)
  // contributes nothing to the emitted codec.
  for (final owner in [
    element,
    ...element.allSupertypes
        .map((supertype) => supertype.element)
        .whereType<ClassElement>()
        .where((supertype) => ArchetypeParser.parse(supertype) != null),
  ]) {
    for (final field in owner.fields) {
      if (field.isStatic) continue;
      if (!seen.add(field.name ?? '')) continue;
      final verdict = _intentEncodability(
        field.type,
        currentLibrary: currentLibrary,
        visited: next,
      );
      if (!verdict.encodable) return (encodable: false, entity: false);
    }
  }
  return (encodable: true, entity: false);
}

/// Whether [type] is a `List`/`Set`/`Map`/`Iterable` (a nested collection
/// element the boundary codec cannot recurse element codecs through).
bool _isCollectionType(DartType type) {
  final element = type.element;
  return element != null &&
      const {'List', 'Set', 'Map', 'Iterable'}.contains(element.name);
}

/// Whether [type] is a `@ZorphyEntity` that is NOT a hierarchy leaf and NOT
/// generic — the only entity shape whose `<T>Patch` implements
/// `ZorphyPatch<T>` directly (issue #606 review).
bool _isStandaloneEntity(DartType type) {
  final element = type.element;
  if (element is! ClassElement) return false;
  final declaration = ArchetypeParser.parse(element);
  if (declaration == null || declaration.kind != ArchetypeKind.entity) {
    return false;
  }
  if (type is InterfaceType && type.typeArguments.isNotEmpty) return false;
  return !_isHierarchyLeaf(element);
}

/// Whether [element] extends another `@ZorphyEntity` (a hierarchy leaf).
bool _isHierarchyLeaf(ClassElement element) {
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is ClassElement && superElement != element) {
      final declaration = ArchetypeParser.parse(superElement);
      if (declaration != null && declaration.kind == ArchetypeKind.entity) {
        return true;
      }
    }
  }
  return false;
}

String _qualifiedName(ClassElement element) {
  final name = element.name ?? '';
  final uri = element.library.uri.toString();
  return '$uri#$name';
}

/// [name] without every `$`, exactly the generator's clean-name rule
/// (`className.replaceAll('$', '')` in node_reader.dart): the emitted class
/// name for a spec `$Foo` (or `$Foo$Bar`) is what the pairing and the boundary
/// classifier must match.
String _cleanName(String? name) => (name ?? '').replaceAll(r'$', '');

/// The type references [type]'s source text writes that its resolved elements
/// do NOT name: the [InvalidType] leaves recovered from source
/// ([declaredTypeText]), net of every name the type tree did resolve, each with
/// the import qualifier it was written under (`p` in `p.Price`).
Set<_UnresolvedReference> _unresolvedTypeReferences(
  DartType type,
  Fragment fragment,
) {
  final resolved = <String>{};
  void collect(DartType current) {
    final name = current.element?.name;
    if (name != null) resolved.add(name);
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        collect(argument);
      }
    }
  }

  collect(type);
  final text = declaredTypeText(type, fragment);
  final matches = _typeIdentifier.allMatches(text).toList(growable: false);
  final references = <_UnresolvedReference>{};
  for (var i = 0; i < matches.length; i++) {
    final match = matches[i];
    final name = match.group(0)!;
    // A dotted name's head is a qualifier, not a type: `p` in `p.Price`.
    if (i + 1 < matches.length &&
        matches[i + 1].start == match.end + 1 &&
        text[match.end] == '.') {
      continue;
    }
    if (resolved.contains(name)) continue;
    final qualifier =
        i > 0 &&
            matches[i - 1].end == match.start - 1 &&
            text[match.start - 1] == '.'
        ? matches[i - 1].group(0)!
        : '';
    references.add((qualifier: qualifier, name: name));
  }
  return references;
}

final _typeIdentifier = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

/// A field type as source text, WITHOUT a trailing `?`.
///
/// [DartType.getDisplayString] carries the nullability suffix itself; the
/// IR keeps nullability in [ZorphyFieldIr.isNullable] so the emitter decides
/// where the `?` goes (a type argument's `?` is not the field's).
String _typeText(DartType type) {
  final text = type.getDisplayString();
  return text.endsWith('?') ? text.substring(0, text.length - 1) : text;
}

/// Index components name a declared instance field, and one index lists a
/// component once (the tuple would be ambiguous while `fields` listed it
/// twice). Extracted from `_resolveSubtree`; same diagnostics, same order.
void _checkIndexes(
  ClassElement element,
  ZorphyNodeIr node,
  List<ZorphyDiagnostic> diagnostics,
) {
  // ZORPHY_E007 (issue #996) — an index component must name a declared
  // instance field, and one index may not list a component twice (the tuple
  // would be ambiguous while `fields` listed it twice).
  if (node.archetype == ArchetypeKind.entity) {
    for (final index in node.indexes) {
      final name = index.effectiveName.isEmpty ? 'index' : index.effectiveName;
      // The descriptor and `<Entity>Indexes` registry are emitted for the
      // entity ROOT only, so a subtype declaration would be honored by mock
      // seeding yet never reach a descriptor. Reject it at the declaration
      // instead of dropping it silently.
      if (node.superTypes.isNotEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" is declared on a subtype; '
                '@ZorphyIndex is only supported on the entity root '
                '--> fix: move the index to the root entity',
          ),
        );
        continue;
      }
      if (index.malformed) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" lists a malformed component; '
                'a component must be a #field, an ordered [#a, #b] list, '
                'or a dot-separated nested @ZorphyValue getter path',
          ),
        );
      }
      if (index.fields.isEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e007InvalidIndex,
            nodeName: node.className,
            message:
                '${node.cleanName} index "$name" declares no components '
                '--> fix: name at least one #field in @ZorphyIndex',
          ),
        );
        continue;
      }
      final seen = <String>{};
      for (final component in index.fields) {
        if (!seen.add(component)) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" lists '
                  '"$component" more than once; declare each component once',
            ),
          );
          continue;
        }
        final problem = component.contains('.')
            ? _resolveNestedIndexPath(element, component).problem
            : (_instanceFieldType(element, component) == null
                  ? 'is not a declared instance field'
                  : null);
        if (problem != null) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" names '
                  '"$component", which $problem '
                  '--> fix: add the field/getter or remove it from the index',
            ),
          );
        }
      }
    }
  }
}

/// The documentation comment lines of [declaration], verbatim (`///` kept).
List<String> _documentationOf(ConstructorDeclaration declaration) {
  final docs = declaration.documentationComment;
  if (docs == null) return const [];
  return List.unmodifiable(
    docs.tokens
        .map((token) => token.lexeme.trimRight())
        .where((line) => line.isNotEmpty),
  );
}

/// Whether [identifier] is the member part of a `.` access (`other.member`).
bool _isQualifiedMember(SimpleIdentifier identifier) {
  final parent = identifier.parent;
  return (parent is PrefixedIdentifier &&
          identical(parent.identifier, identifier)) ||
      (parent is PropertyAccess &&
          identical(parent.propertyName, identifier)) ||
      (parent is MethodInvocation && identical(parent.methodName, identifier));
}

/// The `@ZorphyField(includeIfNull: …)` override on [element], or `null`.
bool? _includeIfNull(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final value = ConstantReader(annotation).peek('includeIfNull');
    if (value != null && !value.isNull) return value.boolValue;
  }
  return null;
}

/// The `@ZorphyField(unknownEnumValue: …)` enum constant on [element], lowered
/// to the source expression the generated part can reference (`Tier.unknown`),
/// or `null` (issue #1275).
String? _unknownEnumValue(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final reader = ConstantReader(annotation).peek('unknownEnumValue');
    if (reader == null || reader.isNull) continue;
    final value = reader.objectValue;
    final enumType = value.type?.element;
    final member = value.variable?.name;
    final enumName = value.type?.getDisplayString();
    if (enumType != null && member != null && enumName != null) {
      final prefix = _importPrefixFor(element, enumType);
      return '${prefix == null ? '' : '$prefix.'}$enumName.$member';
    }
  }
  return null;
}

/// The import prefix [from] uses to name [target]'s library, or `null` when
/// the libraries are the same or the import is unprefixed.
///
/// A prefix can reach the target through a re-export
/// (`import 'barrel.dart' as e;` where the barrel exports the declaring
/// library), so the prefix's resolved namespace is consulted as well as the
/// direct imported library.
String? _importPrefixFor(Element from, Element target) {
  final fromLib = from.library;
  final targetLib = target.library;
  if (fromLib == null || targetLib == null || fromLib == targetLib) {
    return null;
  }
  final targetName = target.name;
  for (final fragment in fromLib.fragments) {
    for (final import in fragment.libraryImports) {
      final prefix = import.prefix;
      if (prefix == null) continue;
      if (import.importedLibrary == targetLib) return prefix.name;
      if (targetName != null && _prefixResolves(prefix, targetName, target)) {
        return prefix.name;
      }
    }
  }
  return null;
}

/// Whether [prefix]'s namespace resolves [name] to [target]'s declaration.
bool _prefixResolves(PrefixFragment prefix, String name, Element target) {
  final found = prefix.element.scope.lookup(name).getter;
  if (found == null) return false;
  if (found == target) return true;
  return found.name == name && found.library?.uri == target.library?.uri;
}

/// How [interface] can be written from [scope]: its bare name when the library
/// sees it directly, `<qualifier>.<name>` when the reference's import prefix
/// exposes it, and null when it is hidden or shadowed.
///
/// A `hide`d interface still leaves the root and its spec visible, so recovery
/// would otherwise record a name the generated part cannot compile against.
String? _visibleTypeText(
  InterfaceType interface,
  String qualifier,
  Scope scope,
) {
  final text = _typeText(interface);
  if (text.isEmpty) return null;
  if (_namesDeclaration(scope.lookup(text).getter, interface.element)) {
    return text;
  }
  if (qualifier.isEmpty) return null;
  final namespace = _namespaceOf(qualifier, scope);
  if (namespace != null &&
      _namesDeclaration(namespace.lookup(text).getter, interface.element)) {
    return '$qualifier.$text';
  }
  return null;
}

/// Whether [found] is the declaration [target] names. The analyzer's namespace
/// views are not guaranteed to hand back the identical element instance, so a
/// match is also accepted on the library-qualified name.
bool _namesDeclaration(Element? found, InterfaceElement target) {
  if (found == null) return false;
  if (found == target) return true;
  final name = target.name;
  return name != null &&
      found.name == name &&
      found.library?.uri == target.library.uri;
}
