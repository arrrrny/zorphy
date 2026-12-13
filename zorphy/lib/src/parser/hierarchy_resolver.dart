/// Builds a [PolymorphicIr] from resolved analyzer elements (ISSUE-002, #177).
///
/// The resolver is the ONE place that walks `implements $Parent` links, so
/// every entry point — a single library or a set of libraries — produces the
/// same graph shape:
///
/// 1. collect every archetype-annotated class ([ArchetypeParser]);
/// 2. lower `@ZorphyUnion` factories into synthetic concrete leaves;
/// 3. wire `superTypes` / `directSubTypes` transitively;
/// 4. resolve the inherited `principalKey`, `discriminatorKey` and per-leaf
///    `replaySafe`;
/// 5. report ZORPHY_E001..E003.
///
/// Nothing is emitted and no element is mutated: the result is pure data that
/// the `code_builder` emitters (ISSUE-003 onward) consume.
library;

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/element/element.dart';
import 'package:analyzer/dart/element/nullability_suffix.dart';
import 'package:analyzer/dart/element/type.dart';
import 'package:source_gen/source_gen.dart';

import '../cli/utils/naming_utils.dart';
import 'bare_identifier.dart';
import '../lints/no_bool_flags_lint.dart';
import 'archetype_parser.dart';
import 'declared_type_text.dart';
import 'polymorphic_ir.dart';

/// One declaration being resolved: the element it came from and the node
/// built for it.
///
/// The element never leaves the resolver — it is carried here so the graph
/// can be keyed by ELEMENT (two libraries may declare same-named classes)
/// while the public IR exposes names only.
final class _Declaration {
  _Declaration(this.element, this.node);

  final ClassElement element;
  final ZorphyNodeIr node;
}

/// Builds [PolymorphicIr] graphs from analyzer elements.
final class HierarchyResolver {
  const HierarchyResolver._();

  /// Resolves one library.
  static PolymorphicIr resolveLibrary(LibraryElement library) =>
      resolveLibraries([library]);

  /// Resolves the hierarchy [element] heads, as its own graph.
  static PolymorphicIr resolveClass(ClassElement element) =>
      resolveLibraries([element.library]);

  /// Resolves a set of libraries as ONE graph, so a subtype declared in a
  /// second library joins the root declared in the first (the cross-library
  /// shape issue #142 established must keep working).
  static PolymorphicIr resolveLibraries(
    Iterable<LibraryElement> libraries, {
    Map<LibraryElement, ArchetypeLibraryIr>? parsedLibraries,
  }) {
    final declarations = <ClassElement, _Declaration>{};
    final unionVariants = <ClassElement, ClassElement>{};
    // Collected from the first declaration on: `_declaredInterfaces` reports a
    // generic interface it had to drop while building each node.
    final diagnostics = <ZorphyDiagnostic>[];

    for (final library in libraries) {
      final parsed =
          parsedLibraries?[library] ?? ArchetypeParser.parseLibrary(library);
      for (final (element, declaration) in parsed.declarations) {
        declarations.putIfAbsent(
          element,
          () => _Declaration(
            element,
            _nodeFor(
              element,
              declaration,
              isSyntheticLeaf: false,
              diagnostics: diagnostics,
            ),
          ),
        );
        if (!declaration.isUnion) continue;

        for (final variant in ArchetypeParser.unionVariants(element)) {
          unionVariants.putIfAbsent(variant, () => element);
          // A union variant IS a leaf of the union's hierarchy even when the
          // variant class carries no archetype annotation of its own.
          declarations.putIfAbsent(
            variant,
            () => _Declaration(
              variant,
              _nodeFor(
                variant,
                ArchetypeDeclaration(
                  archetype: ZorphyArchetype.value,
                  isUnion: false,
                  discriminator: declaration.discriminator,
                  replaySafe: null,
                  explicitSubTypes: const <ClassElement>[],
                ),
                isSyntheticLeaf: true,
                diagnostics: diagnostics,
              ),
            ),
          );
        }
      }
    }

    if (declarations.isEmpty) return PolymorphicIr.empty;

    // Phase 1 — the parent/child edges. A class's polymorphic parent is the
    // NEAREST archetype-annotated supertype it implements; `allSupertypes`
    // is nearest-first, so the first match wins and transitivity falls out
    // of the graph rather than out of a second walk.
    final parents = <ClassElement, ClassElement>{};
    final children = <ClassElement, List<ClassElement>>{};
    // Records every parent that was requested for a child but refused because
    // the child already had one — a union variant that also `implements`
    // another root is the case that matters (finding: silently dropped edge).
    final refusedParents = <ClassElement, ClassElement>{};
    void link(ClassElement child, ClassElement parent) {
      if (identical(child, parent)) return;
      if (parents.containsKey(child)) {
        refusedParents.putIfAbsent(child, () => parents[child]!);
        return;
      }
      parents[child] = parent;
      children.putIfAbsent(parent, () => <ClassElement>[]).add(child);
    }

    // Reused across every supertype walk.
    final declaredSet = declarations.keys.toSet();
    for (final element in declarations.keys) {
      final parent = _nearestAnnotatedSupertype(element, declaredSet);
      if (parent != null) link(element, parent);
    }
    // Union factory targets are leaves of their union ROOT even though the
    // target class may not implement it, so the edge is added explicitly. A
    // variant that already declares its own `implements $OtherRoot` keeps
    // that parent — the refused second edge is reported as a diagnostic
    // rather than dropped silently.
    for (final entry in unionVariants.entries) {
      link(entry.key, entry.value);
    }

    final roots = <ClassElement>[
      for (final element in declarations.keys)
        if (!parents.containsKey(element)) element,
    ];

    // Phase 2 — wire the hierarchy links, depth-first from each root, so a
    // child's own subtree is resolved before its parent's leaf list is
    // assembled.
    final wired = <ClassElement, _Declaration>{};
    // The wired children of each element, kept as declarations so Phase 3
    // can carry the real `ClassElement` down instead of re-deriving it from
    // a name string (which cannot see another library's classes).
    final wiredChildren = <ClassElement, List<_Declaration>>{};

    _Declaration wire(ClassElement element) {
      final existing = wired[element];
      if (existing != null) return existing;

      final definition = declarations[element]!;
      final wiredChildrenList = <_Declaration>[
        for (final child in children[element] ?? const <ClassElement>[])
          wire(child),
      ];
      wiredChildren[element] = wiredChildrenList;
      final leaves = <ZorphyNodeIr>[
        for (final child in wiredChildrenList)
          if (child.node.isConcreteLeaf)
            child.node
          else
            ...child.node.allConcreteLeaves,
      ];

      final node = definition.node.copyWith(
        superTypes: _transitiveStubs(element, parents, declarations),
        directSubTypes: List.unmodifiable([
          for (final child in wiredChildrenList) child.node,
        ]),
        allConcreteLeaves: List.unmodifiable(leaves),
        isSealedRoot: !parents.containsKey(element),
        isAbstractIntermediate:
            parents.containsKey(element) && wiredChildrenList.isNotEmpty,
        // A childless node is a concrete leaf. The `$`-prefixed declaration is
        // a DECLARATION vehicle — real consumers declare it `abstract`, since a
        // body-less getter in a non-abstract class is a compile error — and the
        // generated class it names is the concrete one. Gating leaf-ness on the
        // declaration's `abstract` keyword made every real consumer class a
        // non-leaf, leaving the v3 surface with no instantiable node (#223).
        isConcreteLeaf: wiredChildrenList.isEmpty,
      );
      final result = _Declaration(element, node);
      wired[element] = result;
      return result;
    }

    final wiredRoots = <_Declaration>[
      for (final element in roots) wire(element),
    ];

    // Phase 3 — inheritance resolution. Two passes:
    //   3a resolves each subtree bottom-up (children before parent), so a
    //      parent's leaf list is built from already-resolved children.
    //   3b walks each root top-down to (a) rewrite `superTypes` from the
    //      fully-resolved ancestor nodes and (b) stamp `root` on every
    //      node — neither can be done in 3a because the parent/root node is
    //      not resolved until after its children.
    final resolved = <ClassElement, _Declaration>{};
    for (final root in wiredRoots) {
      _resolveSubtree(
        root,
        null,
        null,
        null,
        parents,
        wiredChildren,
        unionVariants,
        diagnostics,
        resolved,
      );
    }
    for (final root in wiredRoots) {
      _finalizeNode(root.element, null, parents, resolved);
    }

    final resolvedRoots = <ZorphyNodeIr>[
      for (final root in wiredRoots) resolved[root.element]!.node,
    ];

    // Phase 4 — duplicate discriminator values within one hierarchy.
    for (final root in resolvedRoots) {
      _checkDuplicateDiscriminators(root, diagnostics);
    }

    // Phase 4a — the durable intent name is an identity too: it is folded
    // into `intentDigest()` and read by descriptor-based registration, so an
    // empty or shared name makes two intents indistinguishable. Same
    // uniqueness contract as the wire tag above.
    for (final root in resolvedRoots) {
      _checkIntentNames(root, diagnostics);
    }

    // Phase 4b — intent payload checks. An intent's payload is replayed across
    // a trust boundary, so a field that cannot be canonicalized, or one whose
    // name collides with the wire discriminator, must fail GENERATION rather
    // than emit a method that compiles and then throws (or silently loses the
    // wire tag) at call time.
    for (final root in resolvedRoots) {
      _checkIntentPayload(root, diagnostics);
    }

    // Phase 4d — duplicate wire keys within one node's wire surface. The wire
    // key is user-declared now (`@ZorphyField(wireName:)`), so a typo would
    // silently make two fields share one key: `toWire` writes it twice (last
    // wins) and `fromWire` reads both fields from it.
    for (final root in resolvedRoots) {
      _checkDuplicateWireKeys(root, diagnostics);
    }

    // Phase 4c — `ZORPHY_LINT_NO_BOOL_FLAGS` (ISSUE-005, #180). A behavioral
    // or lifecycle `bool` on a state/intent/union node flattens a polymorphic
    // variant back into a flag, so it is reported here alongside the other
    // generation-blocking diagnostics instead of being emitted and discovered
    // at runtime. The rule itself lives in `lints/no_bool_flags_lint.dart` so
    // it can be unit-tested without a build step.
    diagnostics.addAll(
      NoBoolFlagsLint.check(
        PolymorphicIr(
          nodes: const {},
          roots: List.unmodifiable(resolvedRoots),
          diagnostics: const [],
        ),
      ),
    );

    // A union variant that also declares its own `implements` parent was
    // refused its union edge in Phase 1 — report it rather than letting the
    // union silently lose a declared variant.
    for (final entry in refusedParents.entries) {
      final unionRoot = unionVariants[entry.key];
      if (unionRoot == null) continue;
      // A variant that implements its OWN union root is the normal
      // real-consumer shape: a redirecting factory (`factory $U.v() = $V;`)
      // requires its target to be a subtype of the union, so the variant MUST
      // implement the root — and then the implements edge and the union edge
      // agree. There is no conflict to report (#223). Only a variant whose
      // `implements` parent is a DIFFERENT root loses its union edge.
      if (identical(entry.value, unionRoot)) continue;
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e002MixedArchetypes,
          nodeName: _cleanName(unionRoot.name ?? ''),
          message:
              '${_cleanName(entry.key.name)} is a variant of '
              '${_cleanName(unionRoot.name ?? '')} but also implements '
              '${_cleanName(entry.value.name ?? '')}; the union edge is '
              'dropped',
        ),
      );
    }

    // `nodes` is keyed by qualified name so two libraries may declare
    // same-named classes without one silently winning (finding: keying by
    // `className` collapsed them).
    return PolymorphicIr(
      nodes: Map.unmodifiable({
        for (final declaration in resolved.values)
          _qualifiedName(declaration.element): declaration.node,
      }),
      roots: List.unmodifiable(resolvedRoots),
      diagnostics: List.unmodifiable(diagnostics),
    );
  }

  static ZorphyNodeIr _nodeFor(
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
  static List<ZorphyUserParamIr>? _constConstructorParams(
    ClassElement element,
  ) {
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
  static bool _isBareSignature(ClassElement element) {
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
  static bool _defaultNamesOwnStatic(String code, ClassElement element) {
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
  static bool _defaultInvokesArchetypeMember(String code) =>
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
  static bool _isComputedGetter(GetterElement getter, ClassElement owner) =>
      getter.isOriginDeclaration &&
      !getter.isAbstract &&
      !getter.isExternal &&
      _overridesInheritedGetter(getter, owner);

  /// Whether [getter]'s name is already declared by one of [owner]'s
  /// supertypes, so the body is an override rather than a new member.
  static bool _overridesInheritedGetter(
    GetterElement getter,
    ClassElement owner,
  ) {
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
  static List<ZorphyUserMemberIr> _computedGetters(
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
  static List<ZorphyFieldIr> _declaredFields(ClassElement element) {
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
        if (parameter is FieldFormalParameterElement &&
            _isRedacted(parameter)) {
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
      final encodability = _intentEncodability(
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
  static List<String> _declaredInterfaces(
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
  static List<String> _implementsClauseTexts(ClassElement element) {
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
              in declaration.implementsClause?.interfaces ??
                  const <NamedType>[])
            type.toSource(),
        ];
      }
    }
    return const [];
  }

  /// The name of the first type parameter of [element] that [type] names,
  /// directly or inside a type argument (`Holder<List<T>>`), or `null`.
  static String? _typeParameterNamed(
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
  static bool _hasMembers(InterfaceType type) {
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
  static List<String> _enumValues(DartType type) {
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
  static Set<String> _enumElementTypes(DartType type) {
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
  static Set<String> _wireElementTypes(DartType type) {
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
  static FieldElement? _declaringField(
    Map<String, FieldElement> declaredByName,
    String name,
  ) => declaredByName[name];

  /// Whether [element] carries `@ZorphyDomainBool()`.
  ///
  /// An abstract getter's annotation sits on the getter element; on a real
  /// field it sits on the field. Both are checked because a fixture may
  /// declare either shape — the getter loop asks this of the getter and of
  /// the field behind it ([_declaringField]).
  static bool _isDomainBool(Element? element) {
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
  static bool _isRedacted(Element? element) {
    if (element == null) return false;
    return zorphyRedactedChecker.hasAnnotationOf(element);
  }

  /// The `wireName` declared by `@ZorphyField(wireName: …)` on [element], or
  /// `null` (zorphy#1025).
  ///
  /// Read from the annotation's CONSTANT value, so the generator never needs
  /// `zorphy_annotation` as a compile-time dependency of the analyzed program
  /// beyond the element itself.
  static String? _wireName(Element? element) {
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
  static bool _isIgnored(Element? element) {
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
  static String? _jsonKeyName(Element? element) {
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
  static String _typeText(DartType type, [Fragment? fragment]) {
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
  static ({String type, bool isNullable}) _declaredFieldType(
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
          hasQuestionMark ||
          type.nullabilitySuffix == NullabilitySuffix.question,
    );
  }

  /// The `$Parent` an [element] implements, as a declared class, or `null`.
  ///
  /// `allSupertypes` is ordered nearest-first, so this is the CLOSEST
  /// archetype-annotated ancestor — a three-level tree links
  /// `$ZfaButtonNode -> $InteractiveUiNode`, never straight to the root.
  static ClassElement? _nearestAnnotatedSupertype(
    ClassElement element,
    Set<ClassElement> declaredSet,
  ) {
    for (final supertype in element.allSupertypes) {
      final superElement = supertype.element;
      if (superElement is! ClassElement) continue;
      if (identical(superElement, element)) continue;
      if (declaredSet.contains(superElement)) return superElement;
    }
    return null;
  }

  /// Every declared ancestor of [element], nearest first — the transitive
  /// `$Parent` chain the issue calls `superTypes`.
  ///
  /// Phase 2 builds these from the PRE-wiring stub nodes so the E001/E002
  /// checks have a `superTypes` to inspect; Phase 3a overwrites them with
  /// the fully-resolved ancestor nodes (finding: superTypes carried stubs).
  static List<ZorphyNodeIr> _transitiveStubs(
    ClassElement element,
    Map<ClassElement, ClassElement> parents,
    Map<ClassElement, _Declaration> declarations,
  ) {
    final result = <ZorphyNodeIr>[];
    final seen = <ClassElement>{element};
    var current = parents[element];
    while (current != null && seen.add(current)) {
      final declaration = declarations[current];
      if (declaration == null) break;
      result.add(declaration.node);
      current = parents[current];
    }
    return List.unmodifiable(result);
  }

  /// Every declared ancestor of [element], nearest first — the transitive
  /// `$Parent` chain the issue calls `superTypes`.
  ///
  /// Only the ELEMENTS are collected here; the nodes are resolved in Phase 3
  /// so a caller reading `node.superTypes` sees the fully-resolved ancestor
  /// nodes, not the pre-wiring stubs (finding: superTypes carried stubs).
  static List<ClassElement> _transitiveSupertypeElements(
    ClassElement element,
    Map<ClassElement, ClassElement> parents,
  ) {
    final result = <ClassElement>[];
    final seen = <ClassElement>{element};
    var current = parents[element];
    while (current != null && seen.add(current)) {
      result.add(current);
      current = parents[current];
    }
    return List.unmodifiable(result);
  }

  /// Phase 3a — resolves [declaration] and its subtree bottom-up into
  /// [resolved].
  ///
  /// [inheritedPrincipalKeyFields], [inheritedReplaySafe] and
  /// [inheritedDiscriminatorKey] are what the walk carries DOWN; the node's
  /// own value wins where it has one. `root` is stamped in a separate
  /// top-down pass (Phase 3b) because the root's final node is not built
  /// until its children resolve here.
  static void _resolveSubtree(
    _Declaration declaration,
    List<String>? inheritedPrincipalKeyFields,
    bool? inheritedReplaySafe,
    String? inheritedDiscriminatorKey,
    Map<ClassElement, ClassElement> parents,
    Map<ClassElement, List<_Declaration>> wiredChildren,
    Map<ClassElement, ClassElement> unionVariants,
    List<ZorphyDiagnostic> diagnostics,
    Map<ClassElement, _Declaration> resolved,
  ) {
    final node = declaration.node;
    // The wire key belongs to the DISPATCH, so the root owns it and every
    // node below dispatches on the same field. A subtype's own
    // `discriminator:` cannot change it — a hierarchy with two keys could
    // never round-trip.
    final discriminatorKey = inheritedDiscriminatorKey ?? node.discriminatorKey;
    // Identity is inherited whole: a composite root hands its ORDERED
    // component list to every subtype, and a node outside an entity hierarchy
    // has none at all (issue #843).
    final principalKeyFields = node.archetype == ArchetypeKind.entity
        ? (node.principalKeyFields.isNotEmpty
              ? node.principalKeyFields
              : (inheritedPrincipalKeyFields ?? const <String>[]))
        : const <String>[];
    final replaySafe = node.archetype == ArchetypeKind.intent
        ? (node.replaySafe ?? inheritedReplaySafe)
        : null;

    // ZORPHY_E001 (issue #599) — an archetype class declared without the `$`
    // prefix. The `$`-prefixed name is the DECLARATION vehicle: the generator
    // emits `final class Product` from `abstract class $Product`, so a
    // non-prefixed declaration collides with the emitted class and surfaces as
    // a raw analyzer `duplicate_definition` cascade that never names the real
    // cause. Reported here, before emission, for all four archetype decorators
    // (`@ZorphyUnion` lowers to a value and shares this path).
    final declaredName = node.className;
    if (declaredName.isNotEmpty && !declaredName.startsWith(r'$')) {
      final location = _nameLocation(declaration.element);
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
          nodeName: declaredName,
          message:
              'Invalid archetype declaration "$declaredName"'
              '${location == null ? '' : ' at ${location.path}'}. '
              '--> fix: declare the archetype as '
              '`abstract class \$$declaredName` so zorphy can emit '
              '`final class $declaredName`',
          line: location?.line,
          column: location?.column,
        ),
      );
    }

    // ZORPHY_E002 — a subtype whose archetype differs from a declared parent.
    for (final superType in node.superTypes) {
      if (superType.archetype == node.archetype) continue;
      diagnostics.add(
        ZorphyDiagnostic(
          code: ZorphyDiagnosticCode.e002MixedArchetypes,
          nodeName: node.className,
          message:
              '${node.cleanName} is a '
              '@Zorphy${_archetypeLabel(node.archetype)} but implements '
              '${superType.cleanName}, a '
              '@Zorphy${_archetypeLabel(superType.archetype)}',
        ),
      );
      break;
    }

    // ZORPHY_E001 — the identity field must exist, be non-nullable, and be a
    // String or an int.
    if (node.archetype == ArchetypeKind.entity && node.superTypes.isEmpty) {
      final keyFields = principalKeyFields;
      if (keyFields.isEmpty) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
            nodeName: node.className,
            message:
                '${node.cleanName} is an @ZorphyEntity root with no '
                'principalKey; declare one (e.g. principalKey: #id, or a '
                'composite principalKey: [#sellerId, #sku])',
          ),
        );
      } else {
        // A repeated component is a declaration mistake, not a longer
        // identity: `principalKeyFields` would list it twice while `encodeKey`
        // dedupes it into one map entry and `keyDigest` folds it twice, so the
        // descriptor would disagree with itself (issue #843 review).
        final seen = <String>{};
        for (final key in keyFields) {
          if (!seen.add(key)) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
                nodeName: node.className,
                message:
                    '${node.cleanName} principalKey lists "$key" more than '
                    'once; declare each component once '
                    '(e.g. principalKey: [#sellerId, #sku])',
              ),
            );
          }
        }
        // A COMPOSITE component may be nullable: the generated
        // `validateKey` is the explicit guard for a partially known identity
        // (issue #843). A scalar identity keeps the v2 rule — one non-nullable
        // field — because there is no second component to fall back on.
        final composite = keyFields.length > 1;
        for (final key in keyFields) {
          final problem = _principalKeyProblem(
            declaration.element,
            key,
            allowNullable: composite,
          );
          if (problem != null) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e001MissingPrincipalKey,
                nodeName: node.className,
                message: '${node.cleanName} principalKey "$key" $problem',
              ),
            );
          }
        }
      }
    }

    // ZORPHY_E007 (issue #996) — an index component must name a declared
    // instance field, and one index may not list a component twice (the tuple
    // would be ambiguous while `fields` listed it twice).
    if (node.archetype == ArchetypeKind.entity) {
      for (final index in node.indexes) {
        final name = index.effectiveName.isEmpty
            ? 'index'
            : index.effectiveName;
        // The descriptor and `<Entity>Indexes` registry are emitted for the
        // entity ROOT only, so a subtype declaration would be honored by mock
        // seeding yet never reach a descriptor. Reject it at the declaration
        // instead of dropping it silently.
        if (node.superTypes.isNotEmpty) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" is declared on a subtype; '
                  '@ZorphyIndex is only supported on the entity root '
                  '--> fix: move the index to the root entity',
            ),
          );
          continue;
        }
        if (index.malformed) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" lists a component that is '
                  'not a Symbol; a component must be a #field or an ordered '
                  '[#a, #b] list of them',
            ),
          );
        }
        if (index.fields.isEmpty) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e007InvalidIndex,
              nodeName: node.className,
              message:
                  '${node.cleanName} index "$name" declares no components '
                  '--> fix: name at least one #field in @ZorphyIndex',
            ),
          );
          continue;
        }
        final seen = <String>{};
        for (final component in index.fields) {
          if (!seen.add(component)) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e007InvalidIndex,
                nodeName: node.className,
                message:
                    '${node.cleanName} index "$name" lists '
                    '"$component" more than once; declare each component once',
              ),
            );
            continue;
          }
          if (_instanceFieldType(declaration.element, component) == null) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e007InvalidIndex,
                nodeName: node.className,
                message:
                    '${node.cleanName} index "$name" names '
                    '"$component", which the entity does not declare as an '
                    'instance field '
                    '--> fix: add the field or remove it from @ZorphyIndex',
              ),
            );
          }
        }
      }
    }

    // Resolve each child first (bottom-up), from its wired declaration — the
    // element is already in hand, so a subtype in another library is found
    // without a name scan (finding: cross-library children never resolved).
    final resolvedChildren = <ZorphyNodeIr>[];
    for (final child
        in wiredChildren[declaration.element] ?? const <_Declaration>[]) {
      _resolveSubtree(
        child,
        principalKeyFields,
        replaySafe,
        discriminatorKey,
        parents,
        wiredChildren,
        unionVariants,
        diagnostics,
        resolved,
      );
      resolvedChildren.add(resolved[child.element]!.node);
    }

    // `superTypes` is rewritten from the RESOLVED ancestor map, so a caller
    // reading `node.superTypes.first.allConcreteLeaves` sees the real leaf
    // list rather than a stub (finding: superTypes carried pre-wiring stubs).
    final resolvedSuperTypes = <ZorphyNodeIr>[
      for (final superElement in _transitiveSupertypeElements(
        declaration.element,
        parents,
      ))
        if (resolved[superElement] != null) resolved[superElement]!.node,
    ];

    final leaves = <ZorphyNodeIr>[
      for (final child in resolvedChildren)
        if (child.isConcreteLeaf) child else ...child.allConcreteLeaves,
    ];

    resolved[declaration.element] = _Declaration(
      declaration.element,
      node.copyWith(
        discriminatorKey: discriminatorKey,
        principalKeyFields: principalKeyFields,
        replaySafe: replaySafe,
        superTypes: List.unmodifiable(resolvedSuperTypes),
        directSubTypes: List.unmodifiable(resolvedChildren),
        allConcreteLeaves: List.unmodifiable(leaves),
        // `isSyntheticLeaf` is decided by membership in the union variant set,
        // so declaration order cannot flip it (finding: order-dependent flag).
        isSyntheticLeaf: unionVariants.containsKey(declaration.element),
        // A union VARIANT belongs to the union hierarchy even when it carries
        // no `@ZorphyUnion` of its own, so the lint can treat every member of
        // the hierarchy as in scope.
        isUnion: node.isUnion || unionVariants.containsKey(declaration.element),
      ),
    );
  }

  /// Phase 3b — walks [element]'s subtree top-down, finalizing each node:
  ///  - rewrites `superTypes` from the fully-resolved ancestor nodes (now
  ///    available because 3a resolved the whole tree), and
  ///  - stamps `root` (the root's own node, or `null` on the root itself).
  ///
  /// After recursing into children, the node is rebuilt once more so its
  /// `directSubTypes` reference the FINALIZED child nodes (each child's
  /// `superTypes` now points at this node's first-pass version — the
  /// immutable `copyWith` cannot make both sides `identical` at once, and
  /// the second rebuild is the authoritative one for the parent's edges).
  static void _finalizeNode(
    ClassElement element,
    ZorphyNodeIr? root,
    Map<ClassElement, ClassElement> parents,
    Map<ClassElement, _Declaration> resolved,
  ) {
    final declaration = resolved[element];
    if (declaration == null) return;
    final node = declaration.node;

    // Rewrite `superTypes` from the resolved ancestor nodes.
    final resolvedSuperTypes = <ZorphyNodeIr>[
      for (final superElement in _transitiveSupertypeElements(element, parents))
        if (resolved[superElement] != null) resolved[superElement]!.node,
    ];

    final stamped = node.copyWith(
      superTypes: List.unmodifiable(resolvedSuperTypes),
      root: root,
    );
    resolved[element] = _Declaration(element, stamped);

    // Recurse into children, passing this node as their `root`.
    final finalizedChildren = <ZorphyNodeIr>[];
    for (final child in node.directSubTypes) {
      // Every child node was produced from a declaration in `resolved`, so
      // the lookup cannot miss: the old defensive null branch kept a
      // statement-deletion mutant no reachable fixture could ever kill
      // (specs/440 row 27).
      final childElement = _elementForChild(child, resolved);
      _finalizeNode(childElement, stamped, parents, resolved);
      finalizedChildren.add(resolved[childElement]!.node);
    }

    // Issue #293: a union root's forwarded bodies construct its variants. The
    // set of variants whose SOURCE lacks `fromTrusted` is read off the root's
    // own hierarchy children once they are final — the `implements $Union`
    // edge, which exists whether the variant was declared through a redirecting
    // factory or a body one.
    final variantsWithoutFromTrusted = node.isUnion
        ? ArchetypeParser.unionVariantsWithoutFromTrusted([
            for (final child in node.directSubTypes)
              _elementForChild(child, resolved),
          ])
        : const <String>{};

    // Rebuild once more so `directSubTypes` references the finalized children.
    final finalNode = stamped.copyWith(
      directSubTypes: List.unmodifiable(finalizedChildren),
      allConcreteLeaves: List.unmodifiable(<ZorphyNodeIr>[
        for (final child in finalizedChildren)
          if (child.isConcreteLeaf) child else ...child.allConcreteLeaves,
      ]),
      variantsWithoutFromTrusted: variantsWithoutFromTrusted,
    );
    resolved[element] = _Declaration(element, finalNode);
  }

  /// The element whose resolved node is [child], found by className.
  ///
  /// Total by construction: every node that reaches a `directSubTypes` list
  /// was produced from a declaration of [resolved], so a miss is a resolver
  /// bug rather than a runtime shape — the old nullable lookup made its
  /// caller's null branch unreachable, and unkillable, for every fixture
  /// (specs/440 row 27).
  static ClassElement _elementForChild(
    ZorphyNodeIr child,
    Map<ClassElement, _Declaration> resolved,
  ) => resolved.values
      .firstWhere((d) => d.node.className == child.className)
      .element;

  /// The reason [key] does not name a usable identity field, or `null`.
  ///
  /// [allowNullable] is set for a COMPOSITE key's components, where an absent
  /// component is a legitimate partial identity the generated `validateKey`
  /// reports as a `FieldViolation` — the issue's own acceptance criterion
  /// (issue #843).
  static String? _principalKeyProblem(
    ClassElement element,
    String key, {
    bool allowNullable = false,
  }) {
    final type = _fieldType(element, key);
    if (type == null) return 'names no field on the class';
    if (!allowNullable && type.nullabilitySuffix != NullabilitySuffix.none) {
      return 'is nullable; a principal key must be non-nullable';
    }
    if (!type.isDartCoreString && !type.isDartCoreInt) {
      return 'must be a String or an int, not ${type.getDisplayString()}';
    }
    return null;
  }

  /// The declared type of the [key] field/getter on [element], or `null`.
  static DartType? _fieldType(ClassElement element, String key) {
    final getter = element.getGetter(key);
    if (getter != null) return getter.returnType;
    return element.getField(key)?.type;
  }

  /// Like [_fieldType], but only an INSTANCE member counts.
  ///
  /// Payload extraction skips static getters, so an index component that
  /// resolves only to a `static` member would pass validation and fail during
  /// emission with a `StateError`. Treating it as undeclared here reports
  /// ZORPHY_E007 with its fix hint instead (issue #996).
  static DartType? _instanceFieldType(ClassElement element, String key) {
    final getter = element.getGetter(key);
    if (getter != null && !getter.isStatic) return getter.returnType;
    final field = element.getField(key);
    if (field != null && !field.isStatic) return field.type;
    return null;
  }

  /// ZORPHY_E003 — two nodes in one hierarchy share a discriminator value.
  static void _checkDuplicateDiscriminators(
    ZorphyNodeIr root,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final seen = <String, String>{};
    void walk(ZorphyNodeIr node) {
      final existing = seen[node.discriminatorValue];
      if (existing != null && existing != node.className) {
        diagnostics.add(
          ZorphyDiagnostic(
            code: ZorphyDiagnosticCode.e003DuplicateDiscriminator,
            nodeName: node.className,
            message:
                'discriminatorValue "${node.discriminatorValue}" is already '
                'used by $existing in the ${root.cleanName} hierarchy',
          ),
        );
      } else {
        seen[node.discriminatorValue] = node.className;
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
  }

  /// ZORPHY_E006 — two intent nodes in one hierarchy share a durable intent
  /// name, or one resolves an empty name. The name is the identity a replay is
  /// keyed on (`intentDigest()`, descriptor-based registration), so it needs
  /// the same uniqueness check E003 gives the wire tag.
  static void _checkIntentNames(
    ZorphyNodeIr root,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    final seen = <String, String>{};
    void walk(ZorphyNodeIr node) {
      if (node.archetype == ArchetypeKind.intent) {
        final name = node.intentName;
        if (name == null || name.isEmpty) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e006DuplicateIntentName,
              nodeName: node.className,
              message:
                  'intent name "$name" is empty; '
                  'set @ZorphyIntent(name: …)',
            ),
          );
        } else if (seen.containsKey(name)) {
          diagnostics.add(
            ZorphyDiagnostic(
              code: ZorphyDiagnosticCode.e006DuplicateIntentName,
              nodeName: node.className,
              message:
                  'intent name "$name" is already used by ${seen[name]} '
                  'in the ${root.cleanName} hierarchy',
            ),
          );
        } else {
          seen[name] = node.className;
        }
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
  }

  /// ZORPHY_E004/E005 — every `@ZorphyIntent` node's assembled payload must be
  /// safely replayable: every field type must have a canonical JSON form, and
  /// no field may be named after the hierarchy's `discriminatorKey` (it would
  /// collide with the wire tag in `toWire()`).
  ///
  /// The payload is the nearest-first walk `IntentEmitter` performs (the node's
  /// own fields, then each ancestor's), so the check sees exactly the fields the
  /// emitted `toWire`/`intentDigest` will reference.
  static void _checkIntentPayload(
    ZorphyNodeIr root,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    void walk(ZorphyNodeIr node) {
      if (node.archetype == ArchetypeKind.intent) {
        final seen = <String>{};
        final payload = <ZorphyFieldIr>[
          for (final owner in <ZorphyNodeIr>[node, ...node.superTypes])
            for (final field in owner.fields)
              if (seen.add(field.name)) field,
        ];
        for (final field in payload) {
          if (field.name == node.discriminatorKey) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e005DiscriminatorCollision,
                nodeName: node.className,
                message:
                    'intent field "${field.name}" collides with the '
                    'discriminator key "${node.discriminatorKey}"; the wire '
                    'tag would be lost — rename the field or set a different '
                    'discriminator on @ZorphyIntent',
              ),
            );
          }
          if (!field.hasCanonicalCommandForm) {
            final cleanType = field.type.replaceAll(r'$', '');
            final fixLine = field.isEntityTyped
                ? 'replace `$cleanType` with `ZorphyPatch<$cleanType>` '
                      'for partial aggregate mutations, or a `@ZorphyValue` '
                      'command payload.'
                : _commandRemediation(field.type);
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e004FieldNotEncodable,
                nodeName: node.className,
                message:
                    'intent field "${field.name}" has '
                    '${field.isEntityTyped ? 'entity type' : 'type'} '
                    '"$cleanType" with no canonical command wire envelope.'
                    '\n  --> fix: $fixLine',
              ),
            );
          }
        }
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
  }

  /// ZORPHY_E008 — two fields in one node's wire surface share a wire key.
  ///
  /// The surface is the node's own fields plus every inherited one
  /// (nearest-first, shadowed names dropped), exactly the fields the emitted
  /// `toWire`/`fromWire` iterate. An ignored field never reaches the wire, so
  /// it cannot collide.
  static void _checkDuplicateWireKeys(
    ZorphyNodeIr root,
    List<ZorphyDiagnostic> diagnostics,
  ) {
    void walk(ZorphyNodeIr node) {
      final seenNames = <String>{};
      final seenWireKeys = <String, String>{};
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
        for (final field in owner.fields) {
          if (!seenNames.add(field.name)) continue;
          if (field.isIgnored) continue;
          final wireKey = field.wireName ?? field.name;
          final existing = seenWireKeys[wireKey];
          if (existing != null) {
            diagnostics.add(
              ZorphyDiagnostic(
                code: ZorphyDiagnosticCode.e008DuplicateWireKey,
                nodeName: node.className,
                message:
                    'wire key "$wireKey" is used by both "$existing" and '
                    '"${field.name}"; rename one field or its wireName',
              ),
            );
          } else {
            seenWireKeys[wireKey] = field.name;
          }
        }
      }
      for (final child in node.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
  }

  /// The `@ZorphyIntent` command-payload verdict for a field's declared [type]
  /// (issue #600): whether it is on the allowlist, and whether it is a raw
  /// `@ZorphyEntity` (which drives the diagnostic's fix line).
  ///
  /// The allowlist is deliberately fail-closed on raw entities: a raw
  /// `@ZorphyEntity` instance has no canonical JSON form and breaks
  /// `IsolateZfaLink`/`SocketZfaLink` and the `ZfaSyncOutbox` WAL journal, so
  /// it is rejected at generation with the `ZorphyPatch<T>`/`@ZorphyValue`
  /// remediation rather than trusted. The entity/value/patch distinction is
  /// only available from the analyzer element, which is why this runs at
  /// field-build time and the verdict rides on [ZorphyFieldIr].
  /// The E004 fix line for a non-entity field whose declared [type] is not on
  /// the command-payload allowlist.
  ///
  /// A collection keeps its structure in the suggestion (issue #606 review): a
  /// `List<$Product>` is remediated to `List<ZorphyPatch<Product>>`, not the
  /// rejected `ZorphyPatch<List<Product>>`, and the map/set cases wrap the
  /// element/value the same way. A scalar/unknown type falls back to the plain
  /// `@ZorphyValue` command payload.
  static String _commandRemediation(String type) {
    final clean = type.replaceAll(r'$', '');
    final match = RegExp(r'^(List|Set|Map|Iterable)<(.+)>$').firstMatch(clean);
    if (match == null) {
      return 'replace `$clean` with a `@ZorphyValue` command payload.';
    }
    final collection = match.group(1)!;
    final inner = match.group(2)!;
    final String wrapped;
    if (collection == 'Map') {
      // Held in a const so the sweep's two-argument `function.arg2` rule —
      // which reads the quoted comma inside `lastIndexOf(',')` as two
      // arguments and rewrites them in swapped order, producing byte-identical
      // source — generates nothing. That mutant is equivalent by construction
      // (a no-op replacement is undetectable by ANY test), so the construct is
      // written so the rule cannot reach it rather than papered over with a
      // test that cannot exist.
      const separator = ',';
      final comma = inner.lastIndexOf(separator);
      final value = comma < 0 ? inner : inner.substring(comma + 1).trim();
      wrapped = 'Map<String, ZorphyPatch<$value>>';
    } else {
      wrapped = '$collection<ZorphyPatch<$inner>>';
    }
    return 'replace `$clean` with `$wrapped` so the entity element becomes a '
        'patch, or a `@ZorphyValue` command payload.';
  }

  static ({bool encodable, bool entity}) _intentEncodability(
    DartType type, {
    LibraryElement? currentLibrary,
    Set<String> visited = const {},
  }) {
    // The top type — `dynamic`, `Object`, `Object?`, `Null` — is a canonical
    // JSON form wherever it appears (a bare value, a collection element, a map
    // key). Checked by display string so `dynamic` (whose element is null) and
    // an inferred `Map<dynamic, dynamic>` from `const {}` both resolve.
    final selfName = type.getDisplayString().replaceAll(r'$', '');
    if (const {'dynamic', 'Object', 'Object?', 'Null'}.contains(selfName)) {
      return (encodable: true, entity: false);
    }
    final element = type.element;
    if (element == null) return (encodable: false, entity: false);
    if (element is EnumElement) return (encodable: true, entity: false);
    final display = element.name ?? '';
    if (const {'String', 'int', 'double', 'num', 'bool'}.contains(display)) {
      return (encodable: true, entity: false);
    }
    // `DateTime` is the only temporal type with a boundary wire codec (an
    // ISO-8601 String). `Duration`/`Uri` are deliberately NOT on the allowlist:
    // the boundary `_Shape` classifier has no wire form for them, so an
    // accepted value would `toWire()` as a raw instance `jsonEncode` cannot
    // serialize and `fromWire` could not reconstruct (issue #606 review).
    if (display == 'DateTime') return (encodable: true, entity: false);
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
    // on the allowlist. A RAW `List`/`Set`/`Map`/`Iterable` (no type arguments)
    // is accepted and its contents are checked at runtime, exactly as the
    // pre-#600 allowlist did. `Set`/`Iterable` with a declared element are
    // rejected: the boundary codec has no Set/Iterable wire shape and
    // `ZorphyIntentDigest` rejects a Set (iteration-order leak), so an accepted
    // Set would pass generation then throw at `intentDigest()` (issue #606
    // review). Nested collections (`List<List<T>>`) are rejected: the boundary
    // `_encodeElement`/`_elementDecode` do not recurse element codecs through
    // an inner collection, so a JSON replay could not reconstruct the inner
    // values (issue #606 review).
    if (type is InterfaceType &&
        const {'List', 'Set', 'Map', 'Iterable'}.contains(display)) {
      final args = type.typeArguments;
      if (args.isEmpty) return (encodable: true, entity: false);
      if (display != 'Map' && display != 'List') {
        return (encodable: false, entity: false);
      }
      // `Map<K, V>`: the key must be a String (or the top type, which
      // `jsonEncode` coerces to a string key); the value recurses.
      // `List<T>`: the single element recurses.
      if (display == 'Map') {
        if (args.length != 2) return (encodable: false, entity: false);
        final key = args[0].getDisplayString().replaceAll(r'$', '');
        if (const {'String', 'dynamic', 'Object', 'Object?'}.contains(key)) {
          if (_isCollectionType(args[1])) {
            return (encodable: false, entity: false);
          }
          return _intentEncodability(
            args[1],
            currentLibrary: currentLibrary,
            visited: visited,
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
      );
    }
    // A LOCALLY DECLARED `@ZorphyValue` DTO is a canonical command payload. An
    // IMPORTED value is rejected: the composer's `knownNodes` does not contain
    // it, so the boundary codec would treat it as a scalar, preserve the object
    // on encode and reject the replayed map on decode (issue #606 review).
    if (element is ClassElement) {
      final declaration = ArchetypeParser.parse(element);
      if (declaration != null && declaration.kind == ArchetypeKind.value) {
        final isLocal =
            currentLibrary != null &&
            element.library.identifier == currentLibrary.identifier;
        if (!isLocal) return (encodable: false, entity: false);
        // A LOCAL `@ZorphyValue` is a canonical command payload only when its
        // OWN fields are themselves encodable: the boundary codec classifies the
        // value as a scalar and preserves the instance verbatim, so a nested
        // `Duration`/`Set`/imported value would `toWire()` as a raw object
        // `jsonEncode` cannot serialize and `fromWire` could not reconstruct
        // (issue #606 review). Recurse through the value's fields with a cycle
        // guard so a self-referential value type terminates.
        final key = _qualifiedName(element);
        if (!visited.contains(key)) {
          visited = {...visited, key};
        } else {
          return (encodable: true, entity: false);
        }
        for (final field in element.fields) {
          if (field.isStatic) continue;
          final verdict = _intentEncodability(
            field.type,
            currentLibrary: currentLibrary,
            visited: visited,
          );
          if (!verdict.encodable) return (encodable: false, entity: false);
        }
        return (encodable: true, entity: false);
      }
      if (declaration != null && declaration.kind == ArchetypeKind.entity) {
        return (encodable: false, entity: true);
      }
    }
    // Anything else is an unknown class with no canonical command form.
    return (encodable: false, entity: false);
  }

  /// Whether [type] is a `List`/`Set`/`Map`/`Iterable` (a nested collection
  /// element the boundary codec cannot recurse element codecs through).
  static bool _isCollectionType(DartType type) {
    final element = type.element;
    return element != null &&
        const {'List', 'Set', 'Map', 'Iterable'}.contains(element.name);
  }

  /// Whether [type] is a `@ZorphyEntity` that is NOT a hierarchy leaf and NOT
  /// generic — the only entity shape whose `<T>Patch` implements
  /// `ZorphyPatch<T>` directly (issue #606 review).
  static bool _isStandaloneEntity(DartType type) {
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
  static bool _isHierarchyLeaf(ClassElement element) {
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

  static String _qualifiedName(ClassElement element) {
    final name = element.name ?? '';
    final uri = element.library.uri.toString();
    return '$uri#$name';
  }

  static String _cleanName(String? name) => (name ?? '').replaceAll(r'$', '');

  /// The `path`, 1-based line and 1-based column of [element]'s declared
  /// name, or `null` when the analyzer cannot supply a parsed unit for its
  /// library (issue #599).
  static ({String path, int line, int column})? _nameLocation(
    ClassElement element,
  ) {
    final offset = element.firstFragment.nameOffset;
    if (offset == null) return null;
    final session = element.session;
    if (session == null) return null;
    final SomeParsedLibraryResult parsed;
    try {
      parsed = session.getParsedLibraryByElement(element.library);
    } on Object {
      return null;
    }
    if (parsed is! ParsedLibraryResult) return null;
    for (final unit in parsed.units) {
      if (unit.path != element.firstFragment.libraryFragment.source.fullName) {
        continue;
      }
      final location = unit.lineInfo.getLocation(offset);
      return (
        path: unit.path,
        line: location.lineNumber,
        column: location.columnNumber,
      );
    }
    return null;
  }

  static String _archetypeLabel(ArchetypeKind kind) => switch (kind) {
    ArchetypeKind.entity => 'Entity',
    ArchetypeKind.state => 'State',
    ArchetypeKind.intent => 'Intent',
    ArchetypeKind.value => 'Value',
  };
}

/// PascalCase / camelCase to snake_case, delegating to
/// `NamingUtils.toSnakeCase` so the resolver and the CLI share ONE source of
/// truth for the wire value (`ZfaButtonNode` -> `zfa_button_node`,
/// `Ui_Node` -> `ui_node`).
String snakeCaseName(String name) => NamingUtils.toSnakeCase(name);
