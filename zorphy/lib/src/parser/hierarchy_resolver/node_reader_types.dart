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

/// Whether [element] declares the Zorphy wire contract itself: a static
/// `fromWire` returning `ZorphyBoundaryResult<…>`, at no type parameters.
///
/// The shared test of both readers below: [_wireElementTypes] records the
/// type that owns the contract, [_wireInterfaceCodecs] the interface a field
/// type delegates it to.
bool _declaresWireContract(InterfaceElement element) =>
    element.typeParameters.isEmpty &&
    element.methods.any((method) {
      if (!method.isStatic || method.name != 'fromWire') return false;
      final returnType = method.returnType;
      return returnType is InterfaceType &&
          _boundaryResultChecker.isExactlyType(returnType);
    });

/// Whether [element]'s static `fromWire` can be called from BOTH wire sites.
///
/// The boundary codec forwards the recursion policy as optional named
/// arguments (`mode`, `depth`, `maxDepth`), while the patch envelope calls
/// `fromWire(map)` with the map alone. A MISSING named parameter breaks the
/// first call; a REQUIRED one (named or positional) breaks the second. So the
/// signature must take exactly one required positional argument and declare
/// all three named parameters as optional (arrrrny/zorphy#1238 review).
bool _forwardsRecursionPolicy(InterfaceElement element) {
  for (final method in element.methods) {
    if (!method.isStatic || method.name != 'fromWire') continue;
    final parameters = method.formalParameters;
    final positional = parameters.where((p) => p.isRequiredPositional);
    final types = element.library.typeProvider;
    final map = types.mapObjectObjectType.element.instantiate(
      typeArguments: [types.stringType, types.objectQuestionType],
      nullabilitySuffix: NullabilitySuffix.none,
    );
    if (positional.length != 1 ||
        !element.library.typeSystem.isSubtypeOf(map, positional.single.type)) {
      return false;
    }
    if (parameters.any((p) => p.isRequiredNamed)) return false;
    for (final name in const ['mode', 'depth', 'maxDepth']) {
      final matches = parameters.where((p) => p.isNamed && p.name == name);
      if (matches.length != 1 || matches.single.isRequired) return false;
    }
    return true;
  }
  return false;
}

/// The names of types appearing in [type] (itself or as a type argument)
/// that declare the Zorphy wire contract — a static `fromWire` returning
/// `ZorphyBoundaryResult<…>`.
///
/// The boundary codec must decode these through their own codec; a reified
/// `is` test can never succeed for a nested wire value (arrrrny/zorphy#1035).
/// Generic types are excluded: a generic leaf's `fromWire` needs per-type-
/// parameter codecs the node paths cannot forward, and `Box<T>.fromWire` is
/// not valid Dart anyway (fail closed, mirroring `_known`). A type with an
/// unrelated `static fromWire` (e.g. `ZorphyFilter<T>`) is not a wire type.
///
/// A field may name a `@ZorphyValue`'s `$` spec (`$ScrapeTarget`) while the
/// wire contract lives on the generated class beside it (`ScrapeTarget`).
/// The codec classifies by the CLEAN name, so the generated class's name is
/// recorded too (arrrrny/zorphy#1277).
Set<String> _wireElementTypes(DartType type) {
  final names = <String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      final name = _typeText(current);
      if (name.isNotEmpty) names.add(name);
    }
    if (element is ClassElement) {
      // A sibling's generated part is a same-phase output this session cannot
      // read (#1257), so the spec's clean name stands in for the wire class it
      // will declare: the emitted code compiles against it once the part
      // exists (arrrrny/zorphy#1277).
      final name =
          _valueWirePair(element)?.wire.name ?? _samePhaseWireName(element);
      if (name != null && name.isNotEmpty) names.add(name);
    }
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        walk(argument);
      }
    }
  }

  walk(type);
  return Set.unmodifiable(names);
}

/// The `@ZorphyValue` spec [element] belongs to and the class carrying its
/// generated wire contract, when both resolve.
///
/// A consumer may name either the `$`-prefixed spec (`$ScrapeTarget`) or the
/// generated class (`ScrapeTarget`); the archetype annotation lives only on
/// the spec, and the `.zorphy.dart` part that emits `fromWire`/`toWire` is
/// part of the same library. Resolving the pair through the analyzer's
/// library is what lets a value imported from another package be classified
/// exactly like a locally declared one (arrrrny/zorphy#1277).
({ClassElement spec, ClassElement wire})? _valueWirePair(ClassElement element) {
  final declaration = ArchetypeParser.parse(element);
  if (declaration != null) {
    if (declaration.kind != ArchetypeKind.value) return null;
    final wire = _generatedWireClass(element);
    return wire == null ? null : (spec: element, wire: wire);
  }
  // The generated spelling: find the annotated `$` spec it was emitted from.
  final spec = _valueSpecFor(element);
  if (spec == null || !_declaresWireContract(element)) return null;
  return (spec: spec, wire: element);
}

/// The class carrying [spec]'s generated wire contract: [spec] itself when it
/// declares one (an annotated class with no `$` split), else its clean-name
/// sibling in the same library.
ClassElement? _generatedWireClass(ClassElement spec) {
  if (_declaresWireContract(spec)) return spec;
  final clean = _cleanArchetypeName(spec.name ?? '');
  if (clean.isEmpty) return null;
  for (final candidate in spec.library.classes) {
    if (candidate == spec) continue;
    if (candidate.name == clean && _declaresWireContract(candidate)) {
      return candidate;
    }
  }
  return null;
}

/// The clean name of the wire class [element]'s generated part will declare,
/// when that part is a same-phase output this session cannot read.
///
/// build_runner refuses to serve a sibling library's generated part while its
/// importers resolve (`isReadableId` rejects a same-phase output), so the wire
/// class is simply absent from [ClassElement.library]'s classes. Its name is
/// still the spec's clean name, and the emitted code addresses it once the
/// build writes the part, so the `$` spec spelling is accepted from the spec
/// alone (mirroring the imported-union-root recovery of #1257).
///
/// Only an ABSENT class qualifies, and only for a non-generic spec: a
/// readable class with the clean name that declares no wire contract keeps
/// the fail-closed refusal, and a generic spec's generated class cannot
/// declare a static `fromWire` at all ([_declaresWireContract]).
String? _samePhaseWireName(ClassElement element) {
  if (element.typeParameters.isNotEmpty) return null;
  final declaration = ArchetypeParser.parse(element);
  if (declaration == null || declaration.kind != ArchetypeKind.value) {
    return null;
  }
  final name = element.name ?? '';
  if (!name.startsWith(r'$')) return null;
  final clean = _cleanArchetypeName(name);
  if (clean.isEmpty) return null;
  for (final candidate in element.library.classes) {
    if (candidate == element) continue;
    if (candidate.name == clean) return null;
  }
  return clean;
}

/// The `@ZorphyValue` spec [generated] was emitted from, resolved by clean
/// name in the same library.
ClassElement? _valueSpecFor(ClassElement generated) {
  final name = generated.name ?? '';
  if (name.isEmpty) return null;
  for (final candidate in generated.library.classes) {
    if (candidate == generated) continue;
    if (_cleanArchetypeName(candidate.name ?? '') != name) continue;
    final declaration = ArchetypeParser.parse(candidate);
    if (declaration != null && declaration.kind == ArchetypeKind.value) {
      return candidate;
    }
  }
  return null;
}

/// [name] without its leading `$`/`$$` generator prefix.
///
/// Deliberately NOT [_cleanName] (which removes every `$`): an archetype name
/// is a Dart identifier, where `$` is legal INSIDE a name (`$Foo$Bar` is a
/// spec named `Foo$Bar`), and this result is matched EXACTLY against a
/// generated class name. Stripping an interior `$` would make that match
/// impossible, so only the leading generator prefixes are removed.
String _cleanArchetypeName(String name) {
  var clean = name;
  while (clean.startsWith(r'$')) {
    clean = clean.substring(1);
  }
  return clean;
}

/// For each type in [type] (itself or a type argument) that declares the
/// Zorphy wire contract, the name of the ONE directly implemented interface
/// that declares the same contract, keyed by the type's source name
/// (arrrrny/zorphy#1238).
///
/// A generated GraphQL union root implements `<Union>GraphqlWire`, an
/// adapter interface whose static `fromWire` dispatches on `__typename`; the
/// root's own `fromWire` is the native `kind` codec. Recording the adapter
/// lets the codec decode a field through it while the field keeps the sealed
/// root type (assignable and seedable) instead of the interface.
///
/// An explicit interface contract is preferred over the type's own codec, not
/// used as a fallback: the root declares a qualifying `fromWire` too, so a
/// fallback-only rule would never select the adapter (the design note on
/// #1238). Ambiguity fails closed — with two candidate interfaces the choice
/// would be arbitrary, so only the type's own codec is recorded. A candidate
/// whose `fromWire` cannot serve both call sites ([_forwardsRecursionPolicy])
/// is not recorded either: the emitted code would not compile.
Map<String, String> _wireInterfaceCodecs(DartType type) {
  final codecs = <String, String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement && _declaresWireContract(element)) {
      final name = _typeText(current);
      final interface = _singleWireInterface(element.interfaces);
      if (name.isNotEmpty && interface != null) {
        codecs[name] = _typeText(interface);
      }
    }
    if (current is InterfaceType) {
      for (final argument in current.typeArguments) {
        walk(argument);
      }
    }
  }

  walk(type);
  return Map.unmodifiable(codecs);
}

/// The ONE of [interfaces] that declares the Zorphy wire contract and can
/// serve both wire sites, or null when none or several do.
///
/// Ambiguity fails closed: with two candidate interfaces the choice would be
/// arbitrary ([_wireInterfaceCodecs]).
InterfaceType? _singleWireInterface(Iterable<InterfaceType> interfaces) {
  final candidates = <InterfaceType>[
    for (final interface in interfaces)
      if (_declaresWireContract(interface.element) &&
          _forwardsRecursionPolicy(interface.element) &&
          _typeText(interface).isNotEmpty)
        interface,
  ];
  return candidates.length == 1 ? candidates.single : null;
}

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
