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
