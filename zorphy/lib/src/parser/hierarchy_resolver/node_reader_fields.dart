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
    final written = declaredTypeText(type, getter.firstFragment);
    final declared = _declaredFieldType(
      type,
      getter.firstFragment,
      written: written,
    );
    final enumValues = _enumValues(type);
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
        includeIfNull:
            _includeIfNull(getter) ??
            _includeIfNull(_declaringField(declaredByName, name)),
        unknownEnumValue:
            _unknownEnumValue(getter) ??
            _unknownEnumValue(_declaringField(declaredByName, name)),
        // Two declaration forms can carry the annotation (getter and the real
        // field behind it): either saying `false` excludes the field.
        includeInDigest:
            _includeInDigest(getter) &&
            _includeInDigest(_declaringField(declaredByName, name)),
        mockHint:
            _mockHint(getter) ??
            _mockHint(_declaringField(declaredByName, name)),
        constructorDefault: constructorDefaults[name],
        staticMemberNames: staticMemberNames,
        isEnum: enumValues.isNotEmpty,
        enumValues: enumValues,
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
String? _importPrefixFor(Element from, Element target) {
  final fromLib = from.library;
  final targetLib = target.library;
  if (fromLib == null || targetLib == null || fromLib == targetLib) {
    return null;
  }
  for (final fragment in fromLib.fragments) {
    for (final import in fragment.libraryImports) {
      if (import.importedLibrary == targetLib && import.prefix != null) {
        return import.prefix!.name;
      }
    }
  }
  return null;
}
