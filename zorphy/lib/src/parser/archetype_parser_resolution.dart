part of 'archetype_parser.dart';

class ArchetypeResolution {
  /// The `@ZorphyUnion` factory targets of [element], as class elements.
  ///
  /// A union declares its variant set with redirecting factories
  /// (`factory $AsyncStatus.loading() = $Loading;`), so the targets are read
  /// from the constructor elements' `redirectedConstructor` — no source text
  /// is scanned.
  static List<ClassElement> unionVariants(ClassElement element) {
    final variants = <String, ClassElement>{};
    for (final constructor in element.constructors) {
      if (!constructor.isFactory) continue;
      final target = constructor.redirectedConstructor?.enclosingElement;
      if (target is ClassElement) variants[target.name ?? ''] = target;
    }
    return variants.values.toList();
  }

  /// The redirecting variant factories of a `@ZorphyUnion` root, in
  /// declaration order (issue #271).
  ///
  /// A union declares its variants with redirecting factories
  /// (`factory $AppFailure.network({...}) = $NetworkFailure;`); each becomes a
  /// [ZorphyVariantFactoryIr] the sealed root re-emits as a redirecting const
  /// factory. A body factory (`factory $AppFailure.from(...) { ... }`) has no
  /// `redirectedConstructor` and is NOT a variant — it is a user member.
  static List<ZorphyVariantFactoryIr> unionVariantFactories(
    ClassElement element,
  ) {
    final factories = <ZorphyVariantFactoryIr>[];
    for (final constructor in element.constructors) {
      if (!constructor.isFactory) continue;
      final target = constructor.redirectedConstructor?.enclosingElement;
      if (target is! ClassElement) continue;
      final name = constructor.name;
      // Analyzer 14 names an unnamed constructor `new`, not a variant name.
      // Emitting `factory Root.new() = Target;` would be invalid Dart, so an
      // unnamed redirect is dropped — but log it, because `unionVariants`
      // still lists its target and the two readers would otherwise disagree
      // about the variant set with no diagnostic (issue #468).
      if (name == null || name.isEmpty || name == 'new') {
        if (target.name != null) {
          _log.warning(
            'zorphy: union ${element.name ?? r"$"} — skipped unnamed '
            'redirecting factory to ${target.name}: an unnamed redirect would '
            'emit an invalid `factory ${element.name ?? r"$"}.new()`',
          );
        }
        continue;
      }
      final targetName = target.name ?? '';
      factories.add(
        ZorphyVariantFactoryIr(
          name: name,
          variantClassName: targetName,
          variantQualifiedName: targetName.isEmpty
              ? ''
              : '${target.library.uri}#$targetName',
          parameters: constructor.firstFragment.formalParameters
              .map(userParam)
              .toList(),
          // A real analyzer element backs every parameter list built here —
          // including the EMPTY list of `factory $State.idle() = $Idle`. That
          // distinction is what keeps the emitter from re-deriving the list
          // from the variant's fields (#291).
          hasDeclaredParameters: true,
        ),
      );
    }
    return factories;
  }

  /// The user-declared `static` methods and body `factory` constructors of a
  /// `@ZorphyUnion` root, in declaration order (issue #271).
  ///
  /// The signature is read from the analyzer element (lossless); the body is
  /// read from the compilation-unit AST by [classMemberBodies] and spliced by
  /// the emitter. A body factory (`factory $AppFailure.from(...) { ... }`) has
  /// no `redirectedConstructor`; a redirecting factory is a variant, not a user
  /// member.
  /// The qualified identities (`libraryUri#ClassName`) of [variants] whose
  /// SOURCE class declares no `fromTrusted` constructor (issue #293).
  ///
  /// The variants arrive as the union's hierarchy children — the `implements
  /// $Union` edges — not as redirecting-factory targets, because a union may
  /// declare every variant as a BODY factory (zuraffa's `AppFailure` does) and
  /// then has no redirect to read. Constructors are inspected by name, never by
  /// source text. A variant that already declares `fromTrusted` is left out so
  /// its forwarded constructor calls keep the plain `$Variant` → `Variant`
  /// lowering.
  ///
  /// The identity is qualified so two libraries declaring the same variant name
  /// cannot collapse to one bare clean name when the emitter resolves the
  /// variant's fields (arrrrny/zorphy#1447). A hand-built IR may still carry
  /// legacy clean names; the emitter accepts both.
  static Set<String> unionVariantsWithoutFromTrusted(
    Iterable<ClassElement> variants,
  ) {
    final names = <String>{};
    for (final variant in variants) {
      final hasFromTrusted = variant.constructors.any(
        (constructor) => constructor.name == 'fromTrusted',
      );
      if (!hasFromTrusted) {
        final name = variant.name ?? '';
        names.add(name.isEmpty ? '' : '${variant.library.uri}#$name');
      }
    }
    return names;
  }

  static List<ZorphyUserMemberIr> unionUserMembers(
    ClassElement element,
    Map<String, ZorphyMemberBody> bodyByName,
  ) {
    final members = <ZorphyUserMemberIr>[];
    for (final method in element.methods) {
      if (!method.isStatic) continue;
      final name = method.name;
      if (name == null || name.isEmpty) continue;
      final body = bodyByName[name];
      if (body == null) continue;
      members.add(
        _userMember(
          name: name,
          isFactory: false,
          returnType: method.returnType.getDisplayString(),
          typeParameters: List.unmodifiable(
            method.typeParameters.map((p) => p.toString()),
          ),
          parameters: method.firstFragment.formalParameters
              .map(userParam)
              .toList(),
          body: body,
        ),
      );
    }
    for (final constructor in element.constructors) {
      if (!constructor.isFactory) continue;
      // A redirecting factory is a variant, not a user member.
      if (constructor.redirectedConstructor != null) continue;
      final declaredName = constructor.name;
      // The body map keys unnamed constructors as `''`, not analyzer `new`.
      final name = declaredName == 'new' ? '' : declaredName ?? '';
      final body = bodyByName[name];
      if (body == null) continue;
      members.add(
        _userMember(
          name: name,
          isFactory: true,
          returnType: null,
          typeParameters: const [],
          parameters: constructor.firstFragment.formalParameters
              .map(userParam)
              .toList(),
          body: body,
        ),
      );
    }
    return members;
  }

  static ZorphyUserMemberIr _userMember({
    required String name,
    required bool isFactory,
    required String? returnType,
    required List<String> typeParameters,
    required List<ZorphyUserParamIr> parameters,
    required ZorphyMemberBody body,
  }) {
    return ZorphyUserMemberIr(
      name: name,
      isFactory: isFactory,
      returnType: returnType,
      typeParameters: typeParameters,
      parameters: parameters,
      bodySource: body.source,
      bodyIsLambda: body.isLambda,
    );
  }

  /// The IR for one declared [fragment] — shared with the resolver, which
  /// reads a spec's `const` unnamed constructor parameter list the same way
  /// the user-member path does (issue #823).
  static ZorphyUserParamIr userParam(FormalParameterFragment fragment) {
    final p = fragment.element;
    // The parameter type KEEPS its `?`: a user member's signature is spliced
    // verbatim, so `StackTrace? st` must stay nullable (unlike a field, whose
    // nullability the emitter re-applies from a separate flag).
    return ZorphyUserParamIr(
      name: p.name ?? '',
      type: declaredTypeText(p.type, fragment),
      isNamed: p.isNamed,
      isRequired: p.isRequired,
      isOptionalPositional: p.isOptionalPositional,
      defaultValue: p.defaultValueCode,
      // A field formal (`this.x`) initializes storage; a plain parameter only
      // reaches it through an initializer. The mirror must tell them apart, or
      // it would emit `this.x` AND the initializer that assigns `x`.
      isFieldFormal: p is FieldFormalParameterElement,
      // A super formal forwards to a superclass constructor the mirror has no
      // contract for, so the constructor carrying one is refused whole.
      isSuperFormal: p is SuperFormalParameterElement,
    );
  }

  /// Reads the ORIGINAL body source of [element]'s class members, keyed by
  /// source name — a method by its name, a constructor by its name (`''` for an
  /// unnamed one).
  ///
  /// The analyzer's element model in this SDK is fragment-based and does not
  /// expose a lossless `toSource()` on members, so the body is read from the
  /// parsed compilation unit: a block body yields its statements' source (the
  /// outer braces are re-added by the emitter), an expression body yields the
  /// expression source WITHOUT the leading `=>` / trailing `;`. A library that
  /// cannot be parsed yields an empty map, and the caller then carries no user
  /// members (fail closed, never a half-rewritten member).
  static Map<String, ZorphyMemberBody> classMemberBodies(ClassElement element) {
    final bodies = <String, ZorphyMemberBody>{};
    final session = element.session;
    if (session == null) return bodies;
    final SomeParsedLibraryResult parsed;
    try {
      parsed = session.getParsedLibraryByElement(element.library);
    } on Object {
      return bodies;
    }
    if (parsed is! ParsedLibraryResult) return bodies;
    for (final unit in parsed.units) {
      for (final declaration in unit.unit.declarations) {
        if (declaration is! ClassDeclaration) continue;
        if (declaration.namePart.typeName.lexeme != element.name) continue;
        for (final member in declaration.body.members) {
          if (member is MethodDeclaration) {
            bodies[member.name.lexeme] = _bodyOf(member.body);
          } else if (member is ConstructorDeclaration) {
            bodies[member.name?.lexeme ?? ''] = _bodyOf(member.body);
          }
        }
      }
    }
    return bodies;
  }

  /// The source of a [FunctionBody]: a block's statements joined by newlines
  /// (braces re-added downstream), or an expression body's expression text
  /// (no `=>` / `;`). An empty body yields an empty block.
  static ZorphyMemberBody _bodyOf(FunctionBody body) {
    if (body is BlockFunctionBody) {
      final statements = body.block.statements;
      if (statements.isEmpty) return const ZorphyMemberBody('', false);
      return ZorphyMemberBody(
        statements.map((s) => s.toSource()).join('\n'),
        false,
      );
    }
    if (body is ExpressionFunctionBody) {
      return ZorphyMemberBody(body.expression.toSource(), true);
    }
    return const ZorphyMemberBody('', false);
  }
}
