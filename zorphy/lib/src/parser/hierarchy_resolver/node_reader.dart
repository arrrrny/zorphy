/// Node construction: the analyzer element -> `ZorphyNodeIr` readers.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

ZorphyNodeIr _nodeFor(
  ClassElement element,
  ArchetypeDeclaration declaration, {
  required bool isSyntheticLeaf,
  required List<ZorphyDiagnostic> diagnostics,
  bool isUnion = false,
}) {
  final className = element.name ?? '';
  final cleanName = className.replaceAll(r'$', '');
  // Issue #271: a union ROOT carries its redirecting variant factories and
  // its user statics/body factories onto the generated sealed class. Only the
  // root declares them; a variant or a non-union node carries none.
  final variantFactories = declaration.isUnion
      ? ArchetypeParser.unionVariantFactories(element)
      : const <ZorphyVariantFactoryIr>[];
  // One parse of the declaration's members feeds both readers: the union
  // root's forwarded user members and every node's computed getters.
  final memberBodies = ArchetypeParser.classMemberBodies(element);
  final userMembers = declaration.isUnion
      ? ArchetypeParser.unionUserMembers(element, memberBodies)
      : const <ZorphyUserMemberIr>[];
  return ZorphyNodeIr(
    className: className,
    cleanName: cleanName,
    qualifiedName: HierarchyResolver._qualifiedName(element),
    archetype: declaration.kind,
    isSealedRoot: false,
    isAbstractIntermediate: false,
    isConcreteLeaf: false,
    superTypes: const [],
    directSubTypes: const [],
    allConcreteLeaves: const [],
    discriminatorKey: declaration.discriminator,
    discriminatorValue: snakeCaseName(cleanName),
    principalKeyFields: declaration.principalKeyFields,
    indexes: declaration.indexes,
    schemaVersion: declaration.schemaVersion,
    migrateWireName: declaration.migrateWireName,
    replaySafe: declaration.replaySafe,
    // The intent's declared identity name (zorphy#844): the annotation's
    // `name:` or, by default, the generated class name — the exact value
    // `runtimeType.toString()` produced on the identity path before the
    // descriptor existed, so a persisted intent name stays resolvable.
    intentName: declaration.kind == ArchetypeKind.intent
        ? declaration.name ?? cleanName
        : null,
    isSyntheticLeaf: isSyntheticLeaf,
    isUnion: isUnion || declaration.isUnion,
    fields: _declaredFields(element),
    typeParameters: List.unmodifiable(
      element.typeParameters.map((parameter) => parameter.toString()),
    ),
    declaredInterfaces: _declaredInterfaces(
      element,
      declaration.kind,
      diagnostics,
    ),
    variantFactories: variantFactories,
    userMembers: userMembers,
    computedGetters: _computedGetters(element, memberBodies),
    constConstructorParams: _constConstructorParams(element),
  );
}

/// The parameter list of the `const` UNNAMED constructor [element] declares,
/// or `null` when it declares none (issue #823).
///
/// The generated concrete class exposes only `fromTrusted`, and that one
/// cannot be `const` as soon as the class holds a collection field, because
/// it snapshots it (`items = List<T>.of(items)`). A spec that writes
/// `const $ZfaRoute({required this.path, this.middleware = const <Type>[]})`
/// asks for a const-constructible archetype — the shape a Dart annotation
/// requires — so its parameter list is carried here for the emitter to
/// mirror onto the concrete class.
///
/// Only the source's own declaration counts. A class with no explicit
/// constructor gets a SYNTHETIC unnamed one that is never `const`, and a
/// `const` NAMED constructor (`const $X.fromSpec(...)`) is not the
/// constructor the generated unnamed one mirrors.
///
/// SIGNATURE ONLY. A mirror copies the parameter list — names, order,
/// requiredness, defaults — and nothing else, so a declaration that states
/// the rest of a constructor's contract is refused (`null`, and the concrete
/// class keeps today's `fromTrusted`-only surface) rather than mirrored
/// without it:
///
///  * an initializer list or an `assert` (`: assert(cents >= 0)`,
///    `: label = text`). Mirroring the parameters alone would hand callers a
///    constructor that accepts what the spec rejects, or skips the transform
///    the spec applies. Both live in the declaration's `initializers` — an
///    `AssertInitializer` IS a `ConstructorInitializer` — so one read covers
///    the two shapes;
///  * a default that names one of the class's OWN static members
///    (`static const fallback = 'x'; const $Example({this.id = fallback})`).
///    The generated class does not re-declare them, so the spliced default
///    would not resolve and the generated library would not compile. A
///    literal, a library-level constant (visible in the shared part) and
///    another type's static all travel unchanged;
///  * a default that names a member of a `$`-prefixed ARCHETYPE
///    (`const $Child(1)`, `$Child.fromTrusted(1)`, `$Child.fallback`).
///    Whether `Child` got a mirrored constructor is a decision made for
///    THAT class (its own declaration may carry an assert, a transform or a
///    redirect), and this per-class resolver cannot know. A `$Child` in
///    TYPE position (`const <$Child>[]`) is lowered to the generated type
///    and travels.
List<ZorphyUserParamIr>? _constConstructorParams(ClassElement element) {
  for (final constructor in element.constructors) {
    if (!constructor.isConst) continue;
    // The analyzer names an unnamed constructor `new` on every class that
    // declares one (the same spelling `unionUserMembers` keys the body map
    // by), so this is the SDK's unnamed marker, not a user-chosen name.
    if (constructor.name != 'new') continue;
    if (!_isBareSignature(element)) return null;
    final params = constructor.firstFragment.formalParameters
        .map(ArchetypeParser.userParam)
        .toList(growable: false);
    for (final param in params) {
      final code = param.defaultValue;
      if (code == null) continue;
      if (_defaultNamesOwnStatic(code, element)) return null;
      if (_defaultInvokesArchetypeMember(code)) return null;
    }
    return List.unmodifiable(params);
  }
  return null;
}

/// Whether [element]'s `const` unnamed constructor is a bare signature — no
/// initializer list, no `assert`, and no redirecting factory (`= _Count`).
///
/// The analyzer's element model exposes neither an initializer nor an
/// assert, so the declaration is read from the parsed AST — the same
/// session read [ArchetypeParser.classMemberBodies] does. It fails CLOSED: a
/// library that cannot be parsed, or a class whose declaration cannot be
/// found, is not mirrored rather than mirrored without consulting its
/// contract.
bool _isBareSignature(ClassElement element) {
  final session = element.session;
  if (session == null) return false;
  final SomeParsedLibraryResult parsed;
  try {
    parsed = session.getParsedLibraryByElement(element.library);
  } on Object {
    return false;
  }
  if (parsed is! ParsedLibraryResult) return false;
  for (final unit in parsed.units) {
    for (final declaration in unit.unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      if (declaration.namePart.typeName.lexeme != element.name) continue;
      for (final member in declaration.body.members) {
        if (member is! ConstructorDeclaration) continue;
        // A named constructor (`$X.fromSpec`) is the spec's own business.
        if (member.name != null) continue;
        // A redirecting factory (`= _Count`) is not a bare signature: the
        // target's asserts and transforms do not travel, so the mirror
        // would accept what the spec's target rejects.
        return member.initializers.isEmpty &&
            member.redirectedConstructor == null;
      }
    }
  }
  return false;
}

/// Whether a const-constructor default [code] names one of [element]'s own
/// static members, which the generated class does not re-declare.
///
/// The same rule [PolymorphicClassEmitter] applies to a forwarded union
/// default (#609), on the syntax the default can actually be: a bare
/// identifier (`fallback`) or a self-qualified reference — `$Example.fallback`
/// in the spec's spelling, which the emitter lowers to `Example.fallback`.
/// Both break in the generated class, which declares no statics; `Tier.pro`
/// names another type's static and resolves.
bool _defaultNamesOwnStatic(String code, ClassElement element) {
  final text = code.trim();
  final specName = element.name ?? '';
  if (specName.isEmpty) return false;
  // `$Example` and the generated `Example` are different spellings of the
  // same class, so a qualifier of either shape is the same reference.
  final generatedName = specName.replaceFirst(r'$', '');
  if (text.startsWith('$specName.') || text.startsWith('$generatedName.')) {
    return true;
  }
  if (!isBareIdentifier(text)) return false;
  return element.fields.any((field) => field.isStatic && field.name == text);
}

/// Whether [code] names a member of a `$`-prefixed archetype
/// (`const $Child(1)`, `$Child.fromTrusted(1)`, `$Child.fallback`).
///
/// The generated class declares only what this generator emitted for it, and
/// whether it got a mirrored constructor is decided for THAT class (its own
/// declaration may carry an assert, a transform or a redirect). A per-class
/// resolver cannot know, so a default that depends on one is refused rather
/// than spliced into a call that may not exist. A `$Child` in TYPE position
/// (`const <$Child>[]`) is lowered to the generated `Child` and resolves, so
/// it is deliberately not matched.
bool _defaultInvokesArchetypeMember(String code) =>
    archetypeMemberReference.hasMatch(code);

/// Whether [getter] is COMPUTED (declared with a body) rather than a
/// payload field (issue #972).
///
/// A field's induced getter is synthetic and an archetype's contract
/// (`String get id;`) is abstract; only an explicit getter with a body is
/// neither. An `external` getter has no body in this library either, so it
/// stays payload.
///
/// The body alone is not enough: `bool get paid => true;` on an entity that
/// inherits no `paid` is a payload member the archetype chooses to spell as a
/// getter, and every long-standing fixture in `test/runtime/` declares
/// payload that way. #972 is about a member that **overrides** one the type
/// already inherits — the union variant that answers its root's getter with a
/// constant. That override adds no wire key of its own (the root already
/// declares the key), so it is computed; a fresh name is not.
bool _isComputedGetter(GetterElement getter, ClassElement owner) =>
    getter.isOriginDeclaration &&
    !getter.isAbstract &&
    !getter.isExternal &&
    _overridesInheritedGetter(getter, owner);

/// Whether [getter]'s name is already declared by one of [owner]'s
/// supertypes, so the body is an override rather than a new member.
bool _overridesInheritedGetter(GetterElement getter, ClassElement owner) {
  final name = getter.name;
  if (name == null || name.isEmpty) return false;
  for (final supertype in owner.allSupertypes) {
    if (supertype.getGetter(name) != null) return true;
  }
  return false;
}

/// The getters [element] COMPUTES instead of storing, with their original
/// body source read from [bodyByName] (issue #972).
///
/// These are emitted verbatim on the generated class and never enter the
/// field list, so no constructor parameter, wire key, `copyWith`, lens or
/// descriptor is generated for them.
List<ZorphyUserMemberIr> _computedGetters(
  ClassElement element,
  Map<String, ZorphyMemberBody> bodyByName,
) {
  final getters = <ZorphyUserMemberIr>[];
  for (final getter in element.getters) {
    if (getter.isStatic || !_isComputedGetter(getter, element)) continue;
    final name = getter.name ?? '';
    final body = bodyByName[name];
    if (name.isEmpty || body == null) continue;
    // A getter has no separate nullability flag downstream (the emitters
    // re-apply a FIELD's `?` from `isNullable`), so the source `?` must
    // already be on the return type text here. `_declaredFieldType` recovers
    // it from the written text when the type is unresolved (#1013): reading
    // only `_typeText` + the suffix declared `RetryStrategy get retry` over a
    // body that returns null.
    final declared = _declaredFieldType(
      getter.returnType,
      getter.firstFragment,
    );
    getters.add(
      ZorphyUserMemberIr(
        name: name,
        isFactory: false,
        returnType: declared.isNullable ? '${declared.type}?' : declared.type,
        typeParameters: const [],
        parameters: const [],
        bodySource: body.source,
        bodyIsLambda: body.isLambda,
      ),
    );
  }
  return List.unmodifiable(getters);
}

/// The fields [element] declares itself, in declaration order.
///
/// Getters are the shape every archetype fixture uses (`String get id;`);
/// real fields are read too so an annotated class that mixes both forms
/// still round-trips. A declaration that inherits its payload from a
/// supertype declares nothing here, and the leaf walk asks the ancestors —
/// which is why this list is the node's OWN fields only.
///
/// `@ZorphyDomainBool()` is read here (getter annotation, then any
/// annotation on the same source field) so the lint downstream never has to
/// touch an element.
List<ZorphyFieldIr> _declaredFields(ClassElement element) {
  final fields = <ZorphyFieldIr>[];
  final seen = <String>{};
  // `element.getters` yields a REAL field's implicit getter too, and that
  // implicit getter carries none of the field's annotations. Build the
  // name→field lookup ONCE here instead of rescanning every field for every
  // getter: O(fields + getters) rather than O(fields × getters). The getter
  // loop claims the name first, so this is the only chance to honour a
  // field-form `@ZorphyDomainBool()` hatch.
  final declaredByName = <String, FieldElement>{
    for (final field in element.fields)
      if (!field.isStatic && field.name != null) field.name!: field,
  };
  // Field-formal defaults (`const $Idle({this.count = 0})`, `const
  // $NetworkFailure(this.message, [this.code = 'unknown'])`) are the values a
  // generated `fromTrusted` call must supply when a root/body factory omits
  // that field (#291). Read them once per class from the source constructors.
  //
  // The same walk reads `@ZorphyRedacted()` from a field-formal parameter
  // (`const $Credential({@ZorphyRedacted() required this.password})`): the
  // analyzer keeps that annotation on the parameter, never on the field it
  // initializes, so neither the getter nor [_declaringField] can see it
  // (zorphy#969 review).
  final constructorDefaults = <String, String>{};
  final redactedParameters = <String>{};
  for (final constructor in element.constructors) {
    for (final fragment in constructor.firstFragment.formalParameters) {
      final parameter = fragment.element;
      var name = parameter.name ?? '';
      if (name.startsWith('this.')) name = name.substring(5);
      if (name.isEmpty) continue;
      if (parameter is FieldFormalParameterElement && _isRedacted(parameter)) {
        redactedParameters.add(parameter.field?.name ?? name);
      }
      final code = parameter.defaultValueCode;
      if (code == null) continue;
      constructorDefaults.putIfAbsent(name, () => code);
    }
  }
  // The leaf's own static-member names (#609). A forwarded field-formal
  // default that names one of these would not resolve in the generated union
  // factory's scope, so the emitter refuses it — while a library-level
  // constant, which the union factory can see, is allowed through.
  final staticMemberNames = {
    for (final field in element.fields)
      if (field.isStatic && (field.name ?? '').isNotEmpty) field.name!,
  };
  for (final getter in element.getters) {
    if (getter.isStatic) continue;
    // A getter with a body is COMPUTED, not a stored field (issue #972):
    // `String? get documentId => null;` must stay a getter on the generated
    // class instead of becoming a constructor parameter and a wire key.
    // Only a body-less getter (the archetype's `String get id;` contract) or
    // a field's induced getter is payload.
    if (_isComputedGetter(getter, element)) continue;
    final name = getter.name ?? '';
    if (!seen.add(name)) continue;
    final type = getter.returnType;
    final declared = _declaredFieldType(type, getter.firstFragment);
    final enumValues = _enumValues(type);
    final encodability = HierarchyResolver._intentEncodability(
      type,
      currentLibrary: element.library,
    );
    fields.add(
      ZorphyFieldIr(
        name: name,
        type: declared.type,
        isNullable: declared.isNullable,
        isDomainBool:
            _isDomainBool(getter) ||
            _isDomainBool(_declaringField(declaredByName, name)),
        isRedacted:
            _isRedacted(getter) ||
            _isRedacted(_declaringField(declaredByName, name)) ||
            redactedParameters.contains(name),
        wireName:
            _wireName(getter) ??
            _wireName(_declaringField(declaredByName, name)) ??
            _jsonKeyName(getter) ??
            _jsonKeyName(_declaringField(declaredByName, name)),
        isIgnored:
            _isIgnored(getter) ||
            _isIgnored(_declaringField(declaredByName, name)),
        constructorDefault: constructorDefaults[name],
        staticMemberNames: staticMemberNames,
        isEnum: enumValues.isNotEmpty,
        enumValues: enumValues,
        enumElementTypes: _enumElementTypes(type),
        wireElementTypes: _wireElementTypes(type),
        hasCanonicalCommandForm: encodability.encodable,
        isEntityTyped: encodability.entity,
      ),
    );
  }
  // No second pass over `element.fields`: every instance field already
  // surfaced as its implicit getter (the invariant the `declaredByName`
  // lookup exists for), so the getter loop has claimed every non-static
  // name first. A fields-only loop could therefore only ever add static
  // members — filtered out before the `fields.add` — making its body
  // unreachable and its mutants unkillable by construction (specs/440
  // row 27). Instance getters in resolved Dart always carry a non-empty
  // name, so no name-emptiness guard exists here either (the `||`/`&&`
  // mutant on a defensive one was unkillable).
  return List.unmodifiable(fields);
}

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
                '${HierarchyResolver._cleanName(element.name ?? '')} implements $text, which '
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
  } on Object {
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
Set<String> _wireElementTypes(DartType type) {
  final names = <String>{};
  void walk(DartType current) {
    final element = current.element;
    if (element is InterfaceElement &&
        element.typeParameters.isEmpty &&
        element.methods.any((method) {
          if (!method.isStatic || method.name != 'fromWire') return false;
          final returnType = method.returnType;
          return returnType is InterfaceType &&
              returnType.element.name == 'ZorphyBoundaryResult';
        })) {
      final name = _typeText(current);
      if (name.isNotEmpty) names.add(name);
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

/// The `wireName` declared by `@ZorphyField(wireName: …)` on [element], or
/// `null` (zorphy#1025).
///
/// Read from the annotation's CONSTANT value, so the generator never needs
/// `zorphy_annotation` as a compile-time dependency of the analyzed program
/// beyond the element itself.
String? _wireName(Element? element) {
  if (element == null) return null;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final name = ConstantReader(annotation).peek('wireName')?.stringValue;
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
}

/// Whether [element] carries `@ZorphyField(ignore: true)` (zorphy#1025).
///
/// `@JsonKey(ignore: true)` is honored too: the first-party annotation wins
/// when it states a value, matching the `wireName` precedence.
bool _isIgnored(Element? element) {
  if (element == null) return false;
  for (final annotation in zorphyFieldChecker.annotationsOf(element)) {
    final ignore = ConstantReader(annotation).peek('ignore')?.boolValue;
    if (ignore != null) return ignore;
  }
  for (final annotation in jsonKeyChecker.annotationsOf(element)) {
    final ignore = ConstantReader(annotation).peek('ignore')?.boolValue;
    if (ignore != null) return ignore;
  }
  return false;
}

/// The `name` declared by `@JsonKey(name: …)` on [element], or `null`.
///
/// Recognized by analyzer URI only: `zorphy_annotation` does not depend on
/// `package:json_annotation`, and this keeps the annotation working until
/// Layer 0 drops it in 3.9.0 (zorphy#1025, Decision 3).
String? _jsonKeyName(Element? element) {
  if (element == null) return null;
  for (final annotation in jsonKeyChecker.annotationsOf(element)) {
    final name = ConstantReader(annotation).peek('name')?.stringValue;
    if (name != null && name.isNotEmpty) return name;
  }
  return null;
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
