/// Type and intent helpers: payload encodability, command remediation and
/// the small type predicates the resolver reads.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// Identity checker for the wire result type: a same-named type declared in
/// another library is not the Zorphy wire contract.
const _boundaryResultChecker = TypeChecker.fromUrl(
  'package:zorphy_annotation/src/boundary.dart#ZorphyBoundaryResult',
);

({bool encodable, bool entity}) _intentEncodability(
  DartType type, {
  LibraryElement? currentLibrary,
  Set<String> visited = const {},
  String? written,
  bool topLevel = false,
}) {
  // `Object`/`Object?` is the JSON value type wherever it appears as a VALUE (a
  // bare value, a collection element, a map key), but an intent field typed
  // `Object?` is exactly as unconstrained as `dynamic`, so `canonical_json`
  // rejects it at the TOP level and this resolver must agree (#1287 review).
  // `Null` has no canonical form anywhere. Checked by display string so an
  // inferred `Map<Object, Object>` from `const {}` resolves. `dynamic` is
  // deliberately NOT accepted (#1024, #1272): it admits any value, including
  // instances with no JSON form, so it has no canonical form anywhere.
  //
  // [written] is the source text when the caller has the field's fragment:
  // an unresolved type's display string is just `InvalidType`, so the written
  // name is the only way to recover its spec (#1272).
  final sourceText = written ?? type.getDisplayString();
  final selfName = sourceText.replaceAll(r'$', '');
  if (selfName == 'Object' || selfName == 'Object?') {
    return (encodable: !topLevel, entity: false);
  }
  if (selfName == 'Null') return (encodable: false, entity: false);
  final element = type.element;
  if (element == null) {
    // A generated class declared in a sibling library's same-phase part is
    // unreadable here (arrrrny/zorphy#1257), so the written name has no
    // element even though its SPEC resolves. Recover the spec and judge it:
    // a `@ZorphyValue`/`@ZorphyUnion` payload is canonical, a raw entity is
    // not, and an unknown name stays fail-closed (#1272).
    final recovered = _specForText(selfName, currentLibrary);
    if (recovered != null) {
      final declaration = ArchetypeParser.parse(recovered);
      if (declaration != null && declaration.kind == ArchetypeKind.value) {
        return _intentEncodability(
          recovered.thisType,
          currentLibrary: recovered.library,
          visited: visited,
        );
      }
      if (declaration != null && declaration.kind == ArchetypeKind.entity) {
        return (encodable: false, entity: true);
      }
    }
    return (encodable: false, entity: false);
  }
  if (element is EnumElement) return (encodable: true, entity: false);
  final display = element.name ?? '';
  if (const {'String', 'int', 'double', 'num', 'bool'}.contains(display)) {
    return (encodable: true, entity: false);
  }
  // `DateTime` (ISO-8601 String) keeps its display-name admission (existing
  // behavior). `Duration` (int microseconds via `ZorphyPatchWire.asDuration`)
  // and `Uri` (String via `Uri.tryParse`) carry canonical boundary wire codecs
  // (#1115: `_Shape.duration` / `_Shape.uri`), admitted only when their
  // declaration IS the dart:core type — a user-declared `class Duration {}`
  // must keep falling through to fail-closed payload validation (review
  // finding on #1468).
  final isCoreLibrary = element.library?.identifier == 'dart:core';
  if (display == 'DateTime') {
    return (encodable: true, entity: false);
  }
  if (isCoreLibrary && const {'Duration', 'Uri'}.contains(display)) {
    return (encodable: true, entity: false);
  }
  // `ZorphyPatch<T>` over a STANDALONE `@ZorphyEntity` `T`: a partial
  // aggregate mutation whose patch implements `ZorphyPatch<T>` directly, so
  // the boundary decoder's `<T>Patch.fromWire` is assignable to the declared
  // type. A generic entity root (`$Box<T>`) is rejected — patch generation
  // skips generic roots, so the decoder name would be invalid — and a
  // hierarchy LEAF is rejected: its patch extends the ROOT's patch and
  // implements only `ZorphyPatch<Root>`, which is not assignable to the
  // declared `ZorphyPatch<Leaf>` (issue #606 review).
  if (display == 'ZorphyPatch' && type is InterfaceType) {
    final args = type.typeArguments;
    if (args.length == 1 && _isStandaloneEntity(args.first)) {
      return (encodable: true, entity: false);
    }
    return (encodable: false, entity: false);
  }
  // Collections: a `List<T>`/`Map<String, V>` whose element/value is itself
  // on the allowlist. A RAW `List`/`Set`/`Map`/`Iterable` is REJECTED: the
  // analyzer instantiates it to its bounds (`List<dynamic>`,
  // `Map<dynamic, dynamic>`), which has no canonical form, and
  // `canonical_json.dart` rejects it too (#1287 review). `Set`/`Iterable`
  // with a declared element are rejected: the boundary codec has no
  // Set/Iterable wire shape and `ZorphyIntentDigest` rejects a Set
  // (iteration-order leak), so an accepted Set would pass generation then
  // throw at `intentDigest()` (issue #606 review). Nested collections
  // (`List<List<T>>`) are rejected: the boundary
  // `_encodeElement`/`_elementDecode` do not recurse element codecs through
  // an inner collection, so a JSON replay could not reconstruct the inner
  // values (issue #606 review).
  if (type is InterfaceType &&
      const {'List', 'Set', 'Map', 'Iterable'}.contains(display)) {
    final args = type.typeArguments;
    final writtenArguments = _typeArguments(sourceText);
    String? writtenAt(int index) =>
        index < writtenArguments.length ? writtenArguments[index] : null;
    if (display != 'Map' && display != 'List') {
      return (encodable: false, entity: false);
    }
    // `Map<K, V>`: the key must be a String (or the top type, which
    // `jsonEncode` coerces to a string key); the value recurses.
    // `List<T>`: the single element recurses.
    if (display == 'Map') {
      if (args.length != 2) return (encodable: false, entity: false);
      final key = (writtenAt(0) ?? args[0].getDisplayString()).replaceAll(
        r'$',
        '',
      );
      if (const {'String', 'Object', 'Object?'}.contains(key)) {
        if (_isCollectionType(args[1])) {
          return (encodable: false, entity: false);
        }
        return _intentEncodability(
          args[1],
          currentLibrary: currentLibrary,
          visited: visited,
          written: writtenAt(1),
        );
      }
      return (encodable: false, entity: false);
    }
    if (args.length != 1) return (encodable: false, entity: false);
    // A nested collection element (`List<List<T>>`, `List<Map<…>>`) has no
    // recursive boundary element codec — reject it (issue #606 review).
    if (_isCollectionType(args[0])) {
      return (encodable: false, entity: false);
    }
    return _intentEncodability(
      args[0],
      currentLibrary: currentLibrary,
      visited: visited,
      written: writtenAt(0),
    );
  }
  // A `@ZorphyValue` DTO is a canonical command payload whether it is
  // declared in this library or IMPORTED (#1272): the generated value carries
  // its own `toWire`/`fromWire`, so an intent in library B can carry a value
  // from library A (same package or a foreign package) exactly as it carries a
  // local one.
  //
  // An imported value qualifies only when its wire contract is readable, or
  // its generated part is a same-phase output the library DECLARES, so the
  // boundary codec classifies it as a nested node from `wireElementTypes` and
  // calls its own `toWire`/`fromWire` (arrrrny/zorphy#1277). Without that
  // contract the codec would treat it as a scalar, preserve the object on
  // encode and reject the replayed map on decode (issue #606 review).
  if (element is ClassElement) {
    final declaration = ArchetypeParser.parse(element);
    if (declaration == null) {
      // A GENERATED archetype class carries no annotation of its own: the
      // SPEC (`$Value`) in the same library does. Recover it so a foreign
      // package's generated value is judged exactly like its spec (#1272).
      final spec = _generatedSpec(element);
      if (spec != null) {
        return _intentEncodability(
          spec.thisType,
          currentLibrary: spec.library,
          visited: visited,
        );
      }
    }
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      // A generic root's static fromWire cannot name its class type
      // parameters (`Payload<T>.fromWire` is not valid Dart), so reject it
      // before reading its variants (#1287 review).
      if (element.typeParameters.isNotEmpty) {
        return (encodable: false, entity: false);
      }
      final isLocal =
          currentLibrary != null &&
          element.library.identifier == currentLibrary.identifier;
      // A sibling's generated part is a same-phase output this session cannot
      // read (#1257), so the spec alone is accepted when its wire class is
      // absent and the library declares that part; the recursive field check
      // below still decides whether the payload has a canonical wire form
      // (arrrrny/zorphy#1277).
      if (!isLocal &&
          _valueWirePair(element) == null &&
          _samePhaseWireName(element) == null) {
        return (encodable: false, entity: false);
      }
      // A `@ZorphyUnion` is a canonical command payload when every variant it
      // dispatches to is one: the root's `fromWire` dispatches on the tag and
      // each variant decodes through its own value codec (#1272).
      if (declaration.isUnion) {
        final key = _qualifiedName(element);
        if (visited.contains(key)) return (encodable: true, entity: false);
        visited = {...visited, key};
        final variants = ArchetypeParser.unionVariants(element);
        if (variants.isEmpty) return (encodable: false, entity: false);
        for (final variant in variants) {
          final variantDeclaration = ArchetypeParser.parse(variant);
          if (variantDeclaration == null) {
            // The resolver lowers an unannotated factory target to a
            // synthetic value leaf, so its payload is checked like one.
            final verdict = _payloadEncodability(variant, visited: visited);
            if (!verdict.encodable) return (encodable: false, entity: false);
            continue;
          }
          final verdict = _intentEncodability(
            variant.thisType,
            currentLibrary: currentLibrary,
            visited: visited,
          );
          if (!verdict.encodable) return (encodable: false, entity: false);
        }
        return (encodable: true, entity: false);
      }
      return _payloadEncodability(element, visited: visited);
    }
    if (declaration != null && declaration.kind == ArchetypeKind.entity) {
      return (encodable: false, entity: true);
    }
    // A field may name the generated class instead of its `$` spec, because
    // the annotation lives only on the spec. Only an IMPORTED one is admitted
    // here: a local generated class is reachable through its spec spelling
    // above, so the local contract stays exactly as it was.
    final pair = _valueWirePair(element);
    if (pair != null) {
      final isLocal =
          currentLibrary != null &&
          pair.spec.library.identifier == currentLibrary.identifier;
      if (!isLocal) {
        return _encodableValueFields(
          pair.spec,
          currentLibrary: currentLibrary,
          visited: visited,
        );
      }
    }
  }
  // Anything else is an unknown class with no canonical command form.
  return (encodable: false, entity: false);
}

/// Whether [element]'s effective payload is canonical-JSON encodable,
/// treating it as a value DTO: every getter in its wire surface recurses
/// through [_intentEncodability] with cycle protection keyed by the qualified
/// name.
///
/// The surface is the nearest-first union the emitters use
/// (`ArchetypeComposer._payloads`): the element's own getters, then each
/// archetype ancestor's, the first declaration of a name winning and computed
/// members excluded. A generic ancestor is skipped: its getters are spelled in
/// terms of its type parameters and this phase has no instantiated type to
/// substitute, so judging them here would reject a valid payload.
///
/// Shared by a declared `@ZorphyValue` and an unannotated `@ZorphyUnion`
/// variant (which the resolver lowers to a synthetic value leaf).
({bool encodable, bool entity}) _payloadEncodability(
  ClassElement element, {
  Set<String> visited = const {},
}) {
  // A generic payload has no addressable codec: a static `fromWire` cannot
  // name class type parameters (`Box<T>.fromWire` is not valid Dart), the same
  // fail-closed rule `_wireElementTypes` applies. Never accept one just
  // because its fields happen to look encodable (#1272).
  if (element.typeParameters.isNotEmpty) {
    return (encodable: false, entity: false);
  }
  final key = _qualifiedName(element);
  if (visited.contains(key)) return (encodable: true, entity: false);
  final next = {...visited, key};
  final seen = <String>{};
  for (final owner in <ClassElement>[element, ..._payloadAncestors(element)]) {
    for (final getter in owner.getters) {
      if (getter.isStatic) continue;
      final name = getter.name ?? '';
      if (!seen.add(name)) continue;
      if (_isComputedGetter(getter, owner)) continue;
      final verdict = _intentEncodability(
        getter.returnType,
        currentLibrary: element.library,
        visited: next,
        written: declaredTypeText(getter.returnType, getter.firstFragment),
      );
      if (!verdict.encodable) return (encodable: false, entity: false);
    }
  }
  return (encodable: true, entity: false);
}

/// [element]'s archetype ancestors, nearest first, in the order their payload
/// is inherited. A generic ancestor is skipped (see [_payloadEncodability]).
Iterable<ClassElement> _payloadAncestors(ClassElement element) sync* {
  for (final supertype in element.allSupertypes) {
    final superElement = supertype.element;
    if (superElement is! ClassElement || superElement == element) continue;
    if (ArchetypeParser.parse(superElement) == null) continue;
    if (superElement.typeParameters.isNotEmpty) continue;
    yield superElement;
  }
}

/// The top-level type arguments written in [text] (`List<A, B>` -> `[A, B]`),
/// or empty when it has none. Each argument is trimmed: the analyzer's display
/// string separates arguments with `, ` (`Map<String, Object?>`), and the
/// recursive verdict compares the text exactly (#1287 review).
///
/// Shares [splitTypeArguments] with the canonical JSON allowlist so both read
/// a nested type the same way; a trailing `?` is the field's nullability, not
/// part of the arguments.
List<String> _typeArguments(String text) {
  var source = text.trim();
  if (source.endsWith('?')) {
    source = source.substring(0, source.length - 1).trim();
  }
  if (!source.endsWith('>')) return const [];
  final open = source.indexOf('<');
  if (open < 0) return const [];
  return [
    for (final argument in splitTypeArguments(
      source.substring(open + 1, source.length - 1),
    ))
      argument.trim(),
  ];
}

/// PascalCase / camelCase to snake_case, delegating to
/// `NamingUtils.toSnakeCase` so the resolver and the CLI share ONE source of
/// truth for the wire value (`ZfaButtonNode` -> `zfa_button_node`,
/// `Ui_Node` -> `ui_node`).
String snakeCaseName(String name) => NamingUtils.toSnakeCase(name);
