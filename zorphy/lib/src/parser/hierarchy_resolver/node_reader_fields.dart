/// Field, interface and member reading for one declaration.
///
/// Part of `hierarchy_resolver.dart`; see the facade for the resolver.
part of '../hierarchy_resolver.dart';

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
List<ZorphyFieldIr> _declaredFields(
  ClassElement element, {
  bool topLevelPayload = false,
  List<ZorphyDiagnostic>? diagnostics,
}) {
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
  // The same walk collects every field-formal parameter element by field name:
  // the analyzer keeps a parameter's annotations (@ZorphyField,
  // @ZorphyDomainBool, @ZorphyMock, @JsonKey, and @ZorphyRedacted per #969)
  // ON THE PARAMETER, never on the field it initializes, so neither the getter
  // nor [_declaringField] can see them. The field IR below falls back to these
  // elements (#1506), so a field-formal parameter's annotations reach the
  // generated wire/seam.
  final unnamedDefaults = <String, String>{};
  final namedDefaults = <String, String>{};
  final formalParamsByField = <String, List<FieldFormalParameterElement>>{};
  for (final constructor in element.constructors) {
    final isUnnamed = constructor.name == null || constructor.name == 'new';
    final defaults = isUnnamed ? unnamedDefaults : namedDefaults;
    for (final fragment in constructor.firstFragment.formalParameters) {
      final parameter = fragment.element;
      var name = parameter.name ?? '';
      if (name.startsWith('this.')) name = name.substring(5);
      if (name.isEmpty) continue;
      if (parameter is FieldFormalParameterElement) {
        final fieldName = parameter.field?.name ?? name;
        (formalParamsByField[fieldName] ??= []).add(parameter);
      }
      final code = parameter.defaultValueCode;
      if (code == null) continue;
      defaults.putIfAbsent(name, () => code);
    }
  }
  // The unnamed constructor's defaults win over a named constructor's
  // competing default for the same field (#1506 item 5).
  final constructorDefaults = <String, String>{
    ...namedDefaults,
    ...unnamedDefaults,
  };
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
    final name = getter.name ?? '';
    // A private member is not archetype payload (issue #1452): reject it with
    // a clear diagnostic instead of silently collecting it as a stored field.
    if (name.startsWith('_')) {
      diagnostics?.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e014PrivateField,
          nodeName: element.name ?? '',
          message:
              '${element.name ?? ''} has a private member $name; '
              'private fields must be public and are not archetype payload',
        ),
      );
      continue;
    }
    // A getter with a body is COMPUTED, not a stored field (issues #972/#1452):
    // `String? get documentId => null;` stays a getter on the generated class
    // instead of becoming a constructor parameter and a wire key. Only a
    // body-less getter (the archetype's `String get id;` contract) or a
    // field's induced getter is payload.
    if (_isComputedGetter(getter, element)) continue;
    if (!seen.add(name)) continue;
    final type = getter.returnType;
    final written = declaredTypeText(type, getter.firstFragment);
    final declared = _declaredFieldType(
      type,
      getter.firstFragment,
      written: written,
    );
    final enumValues = _enumValues(type);
    final enumWireTypes = _enumWireCodecTypes(type, written: written);
    final encodability = _intentEncodability(
      type,
      currentLibrary: element.library,
      written: written,
      topLevel: topLevelPayload,
    );
    // A root declared in an imported library's generated part is invisible to
    // this build (that part is a same-phase output), so its wire interface is
    // recovered from the spec the source library declares (#1257).
    final unresolvedCodecs = _unresolvedWireInterfaceCodecs(
      type,
      getter.firstFragment,
      element.library,
    );
    _checkUnknownEnumValueType(getter, type, element.name ?? '', diagnostics);
    final declaringField = _declaringField(declaredByName, name);
    if (declaringField != null) {
      _checkUnknownEnumValueType(
        declaringField,
        type,
        element.name ?? '',
        diagnostics,
      );
    }
    // A field-formal parameter's annotations live on the parameter, not the
    // field (#1506): fall back to every parameter element that initializes
    // this field, so an unannotated constructor never overwrites an annotated
    // one. Boolean flags are unioned (`any`); value annotations pick the first
    // non-null, preserving getter/field precedence. includeInDigest keeps its
    // AND semantics and is not extended here (it is not a field-formal
    // parameter annotation).
    final formals =
        formalParamsByField[name] ?? const <FieldFormalParameterElement>[];
    for (final formal in formals) {
      _checkUnknownEnumValueType(formal, type, element.name ?? '', diagnostics);
    }
    bool annAny(bool Function(Element?) t) =>
        t(getter) || t(declaringField) || formals.any(t);
    T? annFirst<T>(T? Function(Element?) f) {
      final own = f(getter) ?? f(declaringField);
      if (own != null) return own;
      for (final formal in formals) {
        final value = f(formal);
        if (value != null) return value;
      }
      return null;
    }

    fields.add(
      ZorphyFieldIr(
        name: name,
        type: declared.type,
        isNullable: declared.isNullable,
        isDomainBool: annAny(_isDomainBool),
        isRedacted: annAny(_isRedacted),
        wireName: annFirst(_wireName) ?? annFirst(_jsonKeyName),
        isIgnored: annAny(_isIgnored),
        includeIfNull: annFirst(_includeIfNull),
        unknownEnumValue: annFirst(_unknownEnumValue),
        includeInDigest:
            _includeInDigest(getter) &&
            _includeInDigest(_declaringField(declaredByName, name)),
        mockHint: annFirst(_mockHint),
        constructorDefault: constructorDefaults[name],
        staticMemberNames: staticMemberNames,
        isEnum: enumValues.isNotEmpty,
        enumValues: enumValues,
        enumWireTypes: enumWireTypes,
        enumElementTypes: _enumElementTypes(type, written: written),
        wireElementTypes: Set.unmodifiable({
          ..._wireElementTypes(type, written: written),
          ...unresolvedCodecs.keys,
          ..._unresolvedWireTypes(type, getter.firstFragment, element.library),
        }),
        wireInterfaceCodecs: Map.unmodifiable({
          ..._wireInterfaceCodecs(
            type,
            written: written,
            scope: element.library.firstFragment.scope,
          ),
          ...unresolvedCodecs,
        }),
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
