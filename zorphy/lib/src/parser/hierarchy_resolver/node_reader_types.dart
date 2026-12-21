/// Interface, type-parameter, enum and wire-type reading.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// The plain interfaces [element]'s declaration implements, as source type
/// text, in declaration order (#864).
///
/// `element.interfaces` is every DIRECT interface, including the archetype
/// `$Parent` edge the resolver already lowers into [ZorphyNodeIr.superTypes];
/// an interface whose element is itself an archetype declaration is skipped
/// so the generated class never re-declares a raw `$Parent` the hierarchy
/// owns. Everything else (`KernelContract`, `Container<T>`) is the author's
/// own promise and is kept verbatim, so a generic interface keeps its type
/// arguments.
///
/// The text comes from the declaration's `implements` clause source, not
/// [DartType.getDisplayString]: the analyzer reports the bare name for a
/// prefixed interface (`k.Contract` -> `Contract`), and the emitted part
/// resolves names against the declaration library's imports, where only the
/// prefixed spelling is in scope. Pairing by index is exact because
/// [ClassElement.interfaces] is the clause in declaration order.
///
/// An intent interface whose type arguments name the declaration's OWN type
/// parameters (`Holder<T>` on `$Box<T>`) is dropped with ZORPHY_E006: the
/// generated intent class declares no type parameters, so emitting the
/// clause would produce `Holder<T>` with an undefined `T`.
List<String> _declaredInterfaces(
  ClassElement element,
  ArchetypeKind kind,
  List<ZorphyDiagnostic> diagnostics,
) {
  final resolved = element.interfaces;
  final sourceTexts = _implementsClauseTexts(element);
  final ownTypeParameters = element.typeParameters.toSet();
  final interfaces = <String>[];
  for (var i = 0; i < resolved.length; i++) {
    final interface = resolved[i];
    final interfaceElement = interface.element;
    if (interfaceElement is ClassElement &&
        ArchetypeParser.parse(interfaceElement) != null) {
      continue;
    }
    final text = i < sourceTexts.length
        ? sourceTexts[i]
        : interface.getDisplayString();
    if (kind == ArchetypeKind.intent) {
      final named = _typeParameterNamed(interface, ownTypeParameters);
      if (named != null && _hasMembers(interface)) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e006InterfaceTypeParameter,
            nodeName: element.name ?? '',
            message:
                '${_cleanName(element.name ?? '')} implements $text, which '
                'names its own type parameter $named and declares members; '
                'the generated intent cannot prove it conforms, so the '
                'interface is dropped',
          ),
        );
        continue;
      }
    }
    interfaces.add(text);
  }
  return List.unmodifiable(interfaces);
}

/// The `implements` clause of [element]'s declaration as written, in
/// declaration order, or `const []` when the source cannot be read.
///
/// The parsed AST keeps the author's spelling (import prefixes, generic
/// arguments); its `NamedType.element` is unresolved here, which is why the
/// caller pairs these by index with the resolved [ClassElement.interfaces].
List<String> _implementsClauseTexts(ClassElement element) {
  final session = element.session;
  if (session == null) return const [];
  final SomeParsedLibraryResult parsed;
  try {
    parsed = session.getParsedLibraryByElement(element.library);
  } on AnalysisException {
    return const [];
  }
  if (parsed is! ParsedLibraryResult) return const [];
  for (final unit in parsed.units) {
    for (final declaration in unit.unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      if (declaration.namePart.typeName.lexeme != element.name) continue;
      return [
        for (final type
            in declaration.implementsClause?.interfaces ?? const <NamedType>[])
          type.toSource(),
      ];
    }
  }
  return const [];
}

/// The name of the first type parameter of [element] that [type] names,
/// directly or inside a type argument (`Holder<List<T>>`), or `null`.
String? _typeParameterNamed(
  DartType type,
  Set<TypeParameterElement> parameters,
) {
  if (type is TypeParameterType) {
    final parameter = type.element;
    return parameters.contains(parameter) ? parameter.name : null;
  }
  if (type is InterfaceType) {
    for (final argument in type.typeArguments) {
      final named = _typeParameterNamed(argument, parameters);
      if (named != null) return named;
    }
  }
  return null;
}

/// Whether [type]'s interface declares any instance member beyond the ones
/// `Object` gives every class.
///
/// A marker interface (`Holder<T> {}`) is safe to emit on a generated intent:
/// binding `T` is all it needs. An interface that also declares members is
/// not provably satisfied by the generated surface, so a generic one is
/// dropped (ZORPHY_E006) instead of emitting code that may not compile.
bool _hasMembers(InterfaceType type) {
  final seen = <InterfaceElement>{};
  bool declares(InterfaceElement element) {
    if (!seen.add(element)) return false;
    return element.getters.isNotEmpty ||
        element.methods.isNotEmpty ||
        element.setters.isNotEmpty ||
        element.fields.any((field) => !field.isStatic);
  }

  if (declares(type.element)) return true;
  for (final supertype in type.element.allSupertypes) {
    final element = supertype.element;
    if (element.name == 'Object') continue;
    if (declares(element)) return true;
  }
  return false;
}

/// The member names of [type] when it is an `enum`, in declaration order, or
/// `const []` for any other type (issue #313).
///
/// The seeder enumerates these to seed an enum field by index, and the codec
/// uses the non-empty result as the "this field is an enum" signal — so a
/// field typed by a NON-enum class is never mistaken for one.
List<String> _enumValues(DartType type) {
  final element = type.element;
  if (element is! EnumElement) return const [];
  return [
    for (final member in element.children)
      if (member is FieldElement && member.isEnumConstant)
        if ((member.name ?? '').isNotEmpty) member.name!,
  ];
}

/// The names of enum types appearing as a type argument of [type] — the
/// element of a `List<T>`/Set or the value of a `Map<K, V>` (issue #313
/// review). A collection's own `type.element` is the collection class, so
/// [_enumValues] sees no enum for `List<AccountTier>`; the codec needs the
/// element's name to take its enum decode/encode path. Nested collections are
/// walked so `List<List<AccountTier>>` does not lose the inner enum either.
Set<String> _enumElementTypes(DartType type) {
  final names = <String>{};
  void walk(DartType current) {
    if (current is! InterfaceType) return;
    for (final argument in current.typeArguments) {
      if (argument.element is EnumElement) {
        final name = _typeText(argument);
        if (name.isNotEmpty) names.add(name);
      } else {
        walk(argument);
      }
    }
  }

  walk(type);
  return Set.unmodifiable(names);
}

/// The statically declared field called [name] in [declaredByName], or `null`.
///
/// `element.getters` yields a REAL field's implicit getter too, and that
/// implicit getter carries none of the field's annotations. Without this
/// lookup the getter loop claims the name first and the annotation on the
/// field is never read — the escape hatch documented for fields silently
/// did nothing (finding on PR #216). The map is built once per class in
/// `_declaredFields`, so the lookup is O(1) per getter.
FieldElement? _declaringField(
  Map<String, FieldElement> declaredByName,
  String name,
) => declaredByName[name];

/// Whether [element] carries `@ZorphyDomainBool()`.
///
/// An abstract getter's annotation sits on the getter element; on a real
/// field it sits on the field. Both are checked because a fixture may
/// declare either shape — the getter loop asks this of the getter and of
/// the field behind it ([_declaringField]).
bool _isDomainBool(Element? element) {
  if (element == null) return false;
  return zorphyDomainBoolChecker.hasAnnotationOf(element);
}

/// Whether [element] carries `@ZorphyRedacted()` (zorphy#969).
///
/// Same two declaration forms as [_isDomainBool]: the annotation sits on the
/// getter for an abstract declaration and on the field for a real one, so
/// the getter loop asks this of both. A third form — a field-formal
/// parameter (`const $Credential({@ZorphyRedacted() required this.password})`)
/// — lives on the parameter element, so `_declaredFields`' constructor walk
/// asks this of it directly.
bool _isRedacted(Element? element) {
  if (element == null) return false;
  return zorphyRedactedChecker.hasAnnotationOf(element);
}

/// A field type as source text, WITHOUT a trailing `?`.
///
/// [DartType.getDisplayString] carries the nullability suffix itself; the
/// IR keeps nullability in [ZorphyFieldIr.isNullable] so the emitter decides
/// where the `?` goes (a type argument's `?` is not the field's).
String _typeText(DartType type, [Fragment? fragment]) {
  final text = fragment == null
      ? type.getDisplayString()
      : declaredTypeText(type, fragment);
  return text.endsWith('?') ? text.substring(0, text.length - 1) : text;
}

/// A field's declared type text (without the trailing `?`) AND whether the
/// source declared it nullable.
///
/// The two must be derived together: the emitters re-apply the `?` from
/// [ZorphyFieldIr.isNullable]. Nullability is read from the SOURCE text as
/// well as from [DartType.nullabilitySuffix], because an unresolved type
/// (`InvalidType` — a generated archetype whose part this build has not
/// written yet, a missing import) reports suffix `none` even when the author
/// wrote `RetryStrategy?`, while [declaredTypeText] recovers the written
/// text. Reading only the suffix dropped the `?` and turned the field into a
/// required non-null constructor parameter (zorphy#1013).
({String type, bool isNullable}) _declaredFieldType(
  DartType type,
  Fragment? fragment,
) {
  final text = fragment == null
      ? type.getDisplayString()
      : declaredTypeText(type, fragment);
  final hasQuestionMark = text.endsWith('?');
  return (
    type: hasQuestionMark ? text.substring(0, text.length - 1) : text,
    isNullable:
        hasQuestionMark || type.nullabilitySuffix == NullabilitySuffix.question,
  );
}

/// One type reference the source wrote: the import [qualifier] it was written
/// under (`''` when unprefixed) and the bare type [name].
typedef _UnresolvedReference = ({String qualifier, String name});

/// [reference] exactly as the source wrote it (`Price` or `p.Price`) — the key
/// the emitters look a recovered codec up by.
String _writtenText(_UnresolvedReference reference) =>
    reference.qualifier.isEmpty
    ? reference.name
    : '${reference.qualifier}.${reference.name}';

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
