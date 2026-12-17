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
    qualifiedName: _qualifiedName(element),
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
    // Issue #1169: a value spec's named constructors are mirrored onto the
    // generated class. A union root/variant has its own factory surface
    // (#271), so it is excluded here.
    namedConstructors:
        declaration.kind == ArchetypeKind.value &&
            !declaration.isUnion &&
            !isUnion
        ? _namedConstructors(element)
        : const [],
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
  } on AnalysisException {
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
/// default (#609), over the WHOLE expression: a default is arbitrary const
/// syntax, so `const [fallback]` or `fallback ?? 'y'` references the spec's
/// static just as surely as a bare `fallback` does, and the generated class
/// declares no statics either way. A `.`-qualified reference is another
/// type's member (`Tier.pro`) and resolves, unless the qualifier is the spec
/// itself — `$Example.fallback` in the spec's spelling, which the emitter
/// lowers to `Example.fallback`.
bool _defaultNamesOwnStatic(String code, ClassElement element) {
  final specName = element.name ?? '';
  if (specName.isEmpty) return false;
  // `$Example` and the generated `Example` are different spellings of the
  // same class, so a qualifier of either shape is the same reference.
  final generatedName = specName.replaceFirst(r'$', '');
  final ownStatics = <String>{
    for (final field in element.fields)
      if (field.isStatic) field.name ?? '',
    for (final getter in element.getters)
      if (getter.isStatic) getter.name ?? '',
    for (final method in element.methods)
      if (method.isStatic) method.name ?? '',
  }..remove('');
  final text = _withoutStringLiterals(code);
  for (final match in _identifierToken.allMatches(text)) {
    final name = match.group(0)!;
    final qualifier = _qualifierBefore(text, match.start);
    if (qualifier != null) {
      if (qualifier == specName || qualifier == generatedName) return true;
      continue;
    }
    if (ownStatics.contains(name)) return true;
  }
  return false;
}

/// An identifier token in a source-text expression.
final RegExp _identifierToken = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

/// The identifier a `.`-access at [offset] is qualified by (`Tier` in
/// `Tier.pro`), or `null` when the reference is unqualified.
final RegExp _qualifierPattern = RegExp(r'([A-Za-z_$][A-Za-z0-9_$]*)\s*\.\s*$');

String? _qualifierBefore(String text, int offset) =>
    _qualifierPattern.firstMatch(text.substring(0, offset))?.group(1);

/// A string literal, single- or double-quoted, escapes included.
final RegExp _stringLiteral = RegExp(
  r'''('(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")''',
  dotAll: true,
);

/// [code] with every string literal blanked, so an identifier inside one is
/// not mistaken for a reference.
String _withoutStringLiterals(String code) =>
    code.replaceAll(_stringLiteral, ' ');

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

/// The NAMED constructors [element] declares on a value archetype, in
/// declaration order (issue #1169).
///
/// The element model gives the parameter list losslessly; the initializer
/// list, the redirect target and the documentation exist only in the parsed
/// AST, read here the same way [_isBareSignature] reads a constructor.
///
/// A constructor is carried only when the generated class can reproduce it
/// EXACTLY. Refused here (fail closed, never half-mirrored):
///
///  * a `super` formal or a `super(...)` initializer — the generated class's
///    superclass contract is the emitter's, not the spec's;
///  * a non-empty body (a factory with statements does more than construct);
///  * a default or initializer that names the spec's own static members (the
///    generated class does not re-declare them) or a member of another
///    `$`-prefixed archetype (whether THAT class mirrored anything is its own
///    decision);
///  * `fromTrusted`, which the generated class already declares as its
///    boundary seam.
///
/// The emitter still owns the field-coverage and name-collision checks: they
/// need the generated class's final member set, not the spec's.
List<ZorphyNamedConstructorIr> _namedConstructors(ClassElement element) {
  final session = element.session;
  if (session == null) return const [];
  final SomeParsedLibraryResult parsed;
  try {
    parsed = session.getParsedLibraryByElement(element.library);
  } on AnalysisException {
    return const [];
  }
  if (parsed is! ParsedLibraryResult) return const [];
  final declarations = <String, ConstructorDeclaration>{};
  for (final unit in parsed.units) {
    for (final declaration in unit.unit.declarations) {
      if (declaration is! ClassDeclaration) continue;
      if (declaration.namePart.typeName.lexeme != element.name) continue;
      for (final member in declaration.body.members) {
        if (member is ConstructorDeclaration) {
          declarations[member.name?.lexeme ?? ''] = member;
        }
      }
    }
  }
  final constructors = <ZorphyNamedConstructorIr>[];
  for (final constructor in element.constructors) {
    final name = constructor.name;
    // `new` is the analyzer's unnamed marker, and `fromTrusted` is the seam
    // the generated class already declares.
    if (name == null || name == 'new' || name == 'fromTrusted') continue;
    final declaration = declarations[name];
    if (declaration == null) continue;
    final parameters = constructor.firstFragment.formalParameters
        .map(ArchetypeParser.userParam)
        .toList(growable: false);
    if (parameters.any((parameter) => parameter.isSuperFormal)) continue;
    var portable = true;
    for (final parameter in parameters) {
      final code = parameter.defaultValue;
      if (code == null) continue;
      if (_defaultNamesOwnStatic(code, element) ||
          _defaultInvokesArchetypeMember(code)) {
        portable = false;
        break;
      }
    }
    if (!portable) continue;
    final initializers = <String>[];
    final redirectTarget = declaration.redirectedConstructor?.toSource();
    for (final initializer in declaration.initializers) {
      if (initializer is SuperConstructorInvocation) {
        portable = false;
        break;
      }
      // A generative redirect (`: this.other(...)`) would have to be
      // re-emitted as an initializer, and the target's own checks are the
      // target's business. Refuse it rather than emit it as a factory-style
      // `= target` redirect, which is not the same construct.
      if (initializer is RedirectingConstructorInvocation) {
        portable = false;
        break;
      }
      // A `$Child(...)` / `$Child.member` reference in the initializer is a
      // per-class mirror decision this resolver cannot make; a `$Child` in
      // TYPE position is lowered and resolves, so it stays.
      if (_defaultInvokesArchetypeMember(initializer.toSource()) ||
          _mentionsUnmirrorableMember(
            initializer,
            element,
            shadowed: {for (final parameter in parameters) parameter.name},
          )) {
        portable = false;
        break;
      }
      initializers.add(initializer.toSource());
    }
    if (!portable) continue;
    final body = declaration.body;
    if (body is ExpressionFunctionBody) continue;
    if (body is BlockFunctionBody && body.block.statements.isNotEmpty) {
      continue;
    }
    constructors.add(
      ZorphyNamedConstructorIr(
        name: name,
        isFactory: constructor.isFactory,
        isConst: constructor.isConst,
        parameters: List.unmodifiable(parameters),
        initializers: List.unmodifiable(initializers),
        redirectTarget: redirectTarget,
        documentation: _documentationOf(declaration),
      ),
    );
  }
  return List.unmodifiable(constructors);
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

/// Whether [node] references a member the generated class cannot resolve.
///
/// Type references are fine: the emitter lowers `$Child` to `Child` and the
/// generated class exists. A VALUE reference is not: the spec's own members
/// are not re-declared on the generated class, and another archetype's
/// constructor/member depends on a mirror decision made for that class.
///
/// The AST this walks comes from `getParsedLibraryByElement`, which is
/// UNRESOLVED: `SimpleIdentifier.element` is always `null`, so ownership is
/// decided by NAME against the spec's own declarations. [shadowed] names are
/// excluded because a constructor parameter shadows a member inside its own
/// initializer list (`: value = value` reads the parameter, not the field).
bool _mentionsUnmirrorableMember(
  AstNode node,
  ClassElement element, {
  Set<String> shadowed = const {},
}) {
  final specName = element.name ?? '';
  final generatedName = specName.replaceFirst(r'$', '');
  final ownNames = <String>{
    for (final field in element.fields) field.name ?? '',
    for (final getter in element.getters) getter.name ?? '',
    for (final method in element.methods) method.name ?? '',
  }..remove('');
  var found = false;
  void walk(AstNode current) {
    if (found) return;
    if (current is SimpleIdentifier) {
      // A TYPE reference lowers (`$Child` -> `Child`) and resolves.
      if (current.parent is NamedType) return;
      final name = current.name;
      if (name == specName || name == generatedName) {
        found = true;
        return;
      }
      // `other.member` is another type's business; a bare name is looked up
      // in this class's scope first.
      if (_isQualifiedMember(current)) return;
      if (shadowed.contains(name)) return;
      if (ownNames.contains(name)) {
        found = true;
        return;
      }
      return;
    }
    // The field a `field = value` initializer assigns is not a reference: it
    // is the storage being initialized, and the generated class declares it.
    if (current is ConstructorFieldInitializer) {
      walk(current.expression);
      return;
    }
    for (final child in current.childEntities) {
      if (child is AstNode) walk(child);
    }
  }

  walk(node);
  return found;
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
