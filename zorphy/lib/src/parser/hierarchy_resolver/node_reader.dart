/// Node construction: the analyzer element -> `ZorphyNodeIr` readers.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

/// The node's direct super-types keyed by clean name, with the use-site type
/// arguments (`$IntBox implements $Box<int>` records `Box -> ['int']`).
///
/// This is what lets `PolymorphicClassEmitter.isEmittableChild` tell a
/// concrete instantiation of a generic parent apart from an unrelated node
/// (#1452): `superTypes` alone carries the parent NODES, not the `Box<int>`
/// binding, so a non-generic child of a generic parent was pruned silently.
Map<String, List<String>> _superTypeArguments(ClassElement element) {
  final result = <String, List<String>>{};
  void record(InterfaceType type) {
    final display = type.getDisplayString();
    final bare = display.replaceAll(RegExp(r'<.*>'), '');
    final key = bare.startsWith(r'$') ? bare.substring(1) : bare;
    result[key] = type.typeArguments.map((a) => a.getDisplayString()).toList();
  }
  if (element.supertype != null) record(element.supertype!);
  for (final interface in element.interfaces) {
    record(interface);
  }
  return result;
}

/// Diagnoses the archetype-spec members the model does not support: a mixin
/// that contributes instance fields (invisible to the field collector, so they
/// would be silently dropped) and an extension-typed field (no boundary codec
/// in the archetype model, so it would mis-emit). Both are reported instead of
/// emitting wrong code (issue #1452, criterion 4).
void _checkUnsupportedMixInsAndExtensions(
  ClassElement element,
  List<ZorphyDiagnostic> diagnostics,
) {
  for (final mixin in element.mixins) {
    final mixinElement = mixin.element;
    if (mixinElement.fields.any(
      (f) => !f.isStatic && (f.name ?? '').isNotEmpty,
    )) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
          nodeName: element.name ?? '',
          message: '${element.name} uses mixin '
              '${mixin.getDisplayString()}, which declares '
              'instance fields; mixin fields are not archetype payload and '
              'would be dropped — flatten them into the class',
        ),
      );
      return;
    }
  }
  for (final field in element.fields) {
    if (field.isStatic) continue;
    if (field.type.element is ExtensionTypeElement) {
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e013UnsupportedMixInOrExtension,
          nodeName: element.name ?? '',
          message: '${element.name} has an extension-typed field '
              '${field.name}; extension types are not supported as archetype '
              'payload — flatten it',
        ),
      );
      return;
    }
  }
}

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
  _checkUnsupportedMixInsAndExtensions(element, diagnostics);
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
    // The intent's declared identity field names (zorphy#1273), inherited
    // down the hierarchy by the resolver like `principalKey`.
    identityFields: declaration.identityFields,
    // The intent's declared identity name (zorphy#844): the annotation's
    // `name:` or, by default, the generated class name — the exact value
    // `runtimeType.toString()` produced on the identity path before the
    // descriptor existed, so a persisted intent name stays resolvable.
    intentName: declaration.kind == ArchetypeKind.intent
        ? declaration.name ?? cleanName
        : null,
    isSyntheticLeaf: isSyntheticLeaf,
    isUnion: isUnion || declaration.isUnion,
    fields: _declaredFields(
      element,
      topLevelPayload: declaration.kind == ArchetypeKind.intent,
      diagnostics: diagnostics,
    ),
    typeParameters: List.unmodifiable(
      element.typeParameters.map((parameter) => parameter.toString()),
    ),
    declaredInterfaces: _declaredInterfaces(
      element,
      declaration.kind,
      diagnostics,
    ),
    superTypeArguments: _superTypeArguments(element),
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
/// payload field (issue #972, widened by #1452).
///
/// A field's induced getter is synthetic and an archetype's contract
/// (`String get id;`) is abstract; only an explicit getter with a body is
/// neither. An `external` getter has no body in this library either, so it
/// stays payload.
///
/// #972 treated a getter as computed only when it OVERROOK an inherited one,
/// which silently turned a standalone body getter — `String get fullName =>
/// '$first $last';` — into a required stored field with the body discarded
/// (#1452). The body alone decides it: a getter with a body computes, a
/// body-less (abstract) redeclaration still promises the value and stays
/// payload. `_computedGetters` additionally requires the body to be present in
/// [bodyByName], so a body-less declaration never slips through as computed.
bool _isComputedGetter(GetterElement getter, ClassElement owner) =>
    getter.isOriginDeclaration &&
    !getter.isAbstract &&
    !getter.isExternal;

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
