/// Emits the Dart 3 class shape of a polymorphic hierarchy (ISSUE-003, #178).
///
/// A resolved [PolymorphicIr] root names the hierarchy; the node's own fields
/// arrive beside it because the IR deliberately carries no field data (a
/// field's declaration belongs to the analyzer element the resolver does not
/// expose). Emission is [Class] specs only — `package:code_builder`, no
/// `StringBuffer` and no `generate*` toggles, per the issue's acceptance gate.
///
/// The emitted shape, straight from the issue:
///
/// ```dart
/// sealed class Notification implements $Notification, ZorphyEntityBase<String> {
///   const Notification();
///   @override
///   String get id;
///   @override
///   DateTime get createdAt;
///   @override
///   String get principalKey => id;
/// }
///
/// final class OrderNotification extends Notification implements $OrderNotification {
///   @override
///   final String id;
///   @override
///   final DateTime createdAt;
///   @override
///   final String orderId;
///
///   const OrderNotification.fromTrusted({
///     required this.id,
///     required this.createdAt,
///     required this.orderId,
///   });
///   // copyWith(), ==, hashCode, toString
/// }
/// ```
///
/// Three rules the emitted code depends on:
///
/// 1. A leaf EXTENDS the nearest sealed ancestor, never the root when an
///    intermediate sits between them — Dart requires the superclass to be the
///    immediate polymorphic neighbour.
/// 2. A leaf IMPLEMENTS every transitive `$Parent` interface, so a consumer
///    holding `EmailNotification` also satisfies `Notification`'s contract.
/// 3. `copyWith` clears a nullable field through the [_sentinel] object:
///    `null` as the argument would be indistinguishable from "keep the
///    current value", which is the bug the sentinel exists to prevent.
library;

import 'package:code_builder/code_builder.dart';

import '../ast/type_ref.dart';
import '../parser/bare_identifier.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';
import 'emitter.dart';

/// One declared field of a node: the name, its source type, nullability.
///
/// [type] is the field's type as written in the annotation's class — the
/// `$`-prefixed names are lowered by the emitter the same way every other
/// generator lowers them. [isNullable] is kept separate from [type] so a
/// caller may write `String` + `isNullable: true` without the `?` and still
/// get a nullable parameter in `copyWith`.
final class PolymorphicField {
  /// The field name.
  final String name;

  /// The declared type, `$`-prefixed class names included.
  final String type;

  /// Whether the field may be null.
  ///
  /// Faithful to the source `?`: drives `fromTrusted` requiredness and
  /// `copyWith`'s clear-to-null sentinel (see [_fromTrustedConstructor] and
  /// [_copyWith]). A nullable-bounded type parameter field stays nullable
  /// here even though its redundant `?` is suppressed in the emitted TYPE
  /// TEXT by [suppressQuestionMark].
  final bool isNullable;

  /// Whether hand-built IR explicitly suppresses the source `?`.
  ///
  /// Resolved fields leave this false so nullable generic constructor
  /// parameters remain type-safe (#351).
  final bool suppressQuestionMark;

  /// Whether the source carried `@ZorphyRedacted()` (zorphy#969).
  ///
  /// `toString()` prints a fixed `<redacted>` marker for such a field instead
  /// of interpolating its value; every other emitter ignores it.
  final bool isRedacted;

  /// The source field-formal default (`0`, `'unknown'`), or `null`.
  ///
  /// Carried from [ZorphyFieldIr.constructorDefault] so an emitted call that
  /// omits this field can supply the author's own default (#291).
  final String? constructorDefault;

  /// The leaf's own static-member names, when the resolver could read them.
  ///
  /// A forwarded default that names one of these (`static const defaultP`)
  /// would not resolve in the union factory's scope, so generation refuses it
  /// (#609). A bare identifier that is NOT among these — a library-level
  /// `const kDefault`, visible in the generated shared part — is allowed.
  final Set<String> staticMemberNames;

  const PolymorphicField({
    required this.name,
    required this.type,
    this.isNullable = false,
    this.suppressQuestionMark = false,
    this.isRedacted = false,
    this.constructorDefault,
    this.staticMemberNames = const {},
  });

  /// The type as emitted: the source `?` suffix applied exactly once.
  String get emittedType {
    if (!isNullable || suppressQuestionMark || type.endsWith('?')) return type;
    return '$type?';
  }
}

/// Emits the sealed roots and concrete leaves of one polymorphic hierarchy.
final class PolymorphicClassEmitter {
  /// The marker interface for `@ZorphyEntity` hierarchies, parameterized with
  /// the principal-key type.
  static const String entityBase = 'ZorphyEntityBase';

  /// The marker interface for `@ZorphyState` hierarchies.
  static const String stateBase = 'ZorphyStateBase';

  /// The marker interface for `@ZorphyIntent` hierarchies.
  static const String intentBase = 'ZorphyIntentBase';

  /// The marker interface for `@ZorphyValue` hierarchies.
  static const String valueBase = 'ZorphyValueBase';

  /// The wire capability every emitted class carries: it is added to
  /// `implements` HERE and seeded into the declared-interface dedupe set, so
  /// both must name the exact same interface (#1070).
  static const String wireCapability = 'ZorphyBoundedWireEncodable';

  /// What `toString()` prints in place of a `@ZorphyRedacted()` field's value
  /// (zorphy#969).
  static const String redactedMarker = '<redacted>';

  /// The marker interface for `@ZorphyUnion` hierarchies.
  ///
  /// A union lowers to [ArchetypeKind.value], so the archetype alone cannot
  /// tell a union from a plain value; [ZorphyNodeIr.isUnion] is what separates
  /// them. A consumer bounding `T extends ZorphyUnionBase` must accept a union
  /// variant, so the union root and its members carry this marker instead of
  /// [valueBase] (#284).
  static const String unionBase = 'ZorphyUnionBase';

  /// The `copyWith` sentinel: an object no caller can pass, so `null` means
  /// "clear the field".
  static const String sentinel = '_sentinel';

  /// The distinct private type the sentinel is an instance of. A plain
  /// `const Object()` sentinel is canonical-identical to any `const Object()`
  /// a caller passes, so `copyWith(field: const Object())` would be read as
  /// "keep" instead of "set"; a private class no caller can construct makes
  /// the `identical(...)` test reliable.
  static const String sentinelType = '_ZorphyCopyWithSentinel';

  /// The shared emission pipeline (`code_builder` -> `dart_style`).
  ///
  /// One instance per call is what a fresh [ZorphyEmitter] would already cost;
  /// being a field keeps the emitter itself `const` while still reusing the
  /// pipeline's single formatting path.
  static final ZorphyEmitter _emitter = ZorphyEmitter();

  /// Creates an emitter with the default page width.
  const PolymorphicClassEmitter();

  /// Whether [child] can be emitted as a class directly under [parent]
  /// (issue #231).
  ///
  /// A generic parent needs the child to bind ALL of the parent's type
  /// parameters in its `extends` clause, and the IR carries no interface type
  /// arguments — only each node's own declared parameters. The child binds
  /// them with its OWN type parameters positionally, so the arities must
  /// match: `class SliceData<T> extends AsyncSlice<T>` is emittable, while a
  /// non-generic leaf under a generic parent (it would need a concrete
  /// binding the IR never saw) is not and stays pruned. A non-generic parent
  /// takes no arguments, so any child is emittable under it.
  static bool isEmittableChild(ZorphyNodeIr child, ZorphyNodeIr parent) =>
      parent.typeParameters.isEmpty ||
      child.typeParameters.length == parent.typeParameters.length;

  /// The bare names of [typeParameters] (`T extends num` -> `T`), in order.
  static List<String> bareParameterNames(List<String> typeParameters) => [
    for (final parameter in typeParameters) _bareName(parameter),
  ];

  /// The type-argument list a use-site reference to [node] carries —
  /// `'<T, U>'` for a generic node (its own parameter names, bounds dropped:
  /// a bound is declared once, at the parameter) or `''` for a non-generic
  /// one.
  static String typeArgumentList(ZorphyNodeIr node) =>
      node.typeParameters.isEmpty
      ? ''
      : '<${bareParameterNames(node.typeParameters).join(', ')}>';

  /// The [TypeReference] declaring one type parameter: the name plus its
  /// bound when the declaration carries one (`T extends num`).
  static TypeReference genericParameterSpec(String parameter) {
    final separator = parameter.indexOf(' extends ');
    if (separator == -1) {
      return TypeReference((t) => t.symbol = parameter);
    }
    final name = parameter.substring(0, separator).trim();
    final bound = parameter.substring(separator + ' extends '.length).trim();
    return TypeReference((t) {
      t.symbol = name;
      t.bound = referType(bound);
    });
  }

  /// Whether the type parameter declared as [source] may be used where
  /// [target] is declared: the target's bound must be satisfied by the
  /// source's bound.
  ///
  /// Bounds are compared textually — the emission pipeline has no type system
  /// to ask — so the check is deliberately conservative: an unbounded target
  /// always accepts, a bounded target accepts only the SAME bound, and a
  /// bounded target under an unbounded source refuses. A subtype bound that
  /// would satisfy (`int` under `num`) refuses too; refusing withholds the
  /// dependent surface (a matcher, a morph method) instead of emitting an
  /// argument that violates `type_argument_not_matching_bounds`.
  static bool typeParameterSatisfies(String source, String target) {
    final targetBound = _boundOf(target);
    if (targetBound == null) return true;
    final sourceBound = _boundOf(source);
    if (sourceBound == null) return false;
    return sourceBound == targetBound;
  }

  /// [type] with every identifier in [from] replaced by the name at the same
  /// index in [to] — the positional binding a child's `extends Parent<Own…>`
  /// establishes between the parent's type parameters and its own. The
  /// replacement is one simultaneous pass, so swapped names (`<T, U>` bound
  /// as `<U, T>`) cannot cascade.
  static String substituteTypeParameters(
    String type,
    List<String> from,
    List<String> to,
  ) {
    final mapping = <String, String>{};
    for (var i = 0; i < from.length && i < to.length; i++) {
      if (from[i] != to[i]) mapping[from[i]] = to[i];
    }
    if (mapping.isEmpty) return type;
    return type.replaceAllMapped(
      RegExp('\\b(${mapping.keys.map(RegExp.escape).join('|')})\\b'),
      (match) => mapping[match.group(1)]!,
    );
  }

  /// [field] with its declared type rebound from one scope's type parameters
  /// to another's (see [substituteTypeParameters]). An unchanged type returns
  /// the same instance.
  static PolymorphicField substituteFieldScope(
    PolymorphicField field,
    List<String> from,
    List<String> to,
  ) {
    final substituted = substituteTypeParameters(field.type, from, to);
    if (substituted == field.type) return field;
    return PolymorphicField(
      name: field.name,
      type: substituted,
      isNullable: field.isNullable,
      suppressQuestionMark: field.suppressQuestionMark,
      isRedacted: field.isRedacted,
      constructorDefault: field.constructorDefault,
      staticMemberNames: field.staticMemberNames,
    );
  }

  /// The bound of one type-parameter declaration (`'T extends num'` ->
  /// `'num'`), or `null` when it is unbounded. `dynamic` is no bound at all.
  static String? _boundOf(String parameter) {
    final separator = parameter.indexOf(' extends ');
    if (separator == -1) return null;
    final bound = parameter.substring(separator + ' extends '.length).trim();
    return bound == 'dynamic' ? null : bound;
  }

  /// Every emittable concrete leaf at or below [node], depth-first in
  /// declaration order — the arm set of the matcher emitter and the
  /// source/target set of the morphing emitter.
  ///
  /// A child failing [isEmittableChild] is pruned WITH its subtree (its
  /// parent class is not emitted, so nothing below it can be named either) —
  /// the same rule the class-emission walk applies, kept here so the matcher
  /// and the class emitter can never disagree about what was emitted.
  static List<ZorphyNodeIr> emittableLeaves(ZorphyNodeIr node) {
    final leaves = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      if (current.isConcreteLeaf) {
        leaves.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        if (!isEmittableChild(child, current)) continue;
        walk(child);
      }
    }

    walk(node);
    return leaves;
  }

  /// Emits the whole hierarchy under [root] as one formatted source string.
  ///
  /// [fields] is keyed by a node's `className` (`$UiNode`), matching
  /// [ZorphyNodeIr.className] — the declared identifier, prefixes included.
  /// A node absent from [fields] is emitted with no fields of its own; nodes
  /// with no fields at all (a marker root) are still emitted as valid sealed
  /// classes.
  ///
  /// Every node of the hierarchy is emitted in depth-first pre-order: the root
  /// first, then each subtree — the order a reader expects and the order a
  /// deterministic golden test needs.
  ///
  /// [extraMethods] is keyed by `className` too: members another emitter owns
  /// (the boundary codec's `fromWire`/`toWire`, #223) that must live INSIDE
  /// the emitted classes. They are appended after the value methods, on both
  /// the leaf and the dispatch branches.
  ///
  /// [includeSentinelDeclarations] prepends the library-private [_sentinel]
  /// declarations. They are ONE-per-library: a caller composing SEVERAL
  /// hierarchies into one part passes `true` for the first and `false` for
  /// the rest, or the duplicate declarations are a compile error (#223).
  String emit({
    required ZorphyNodeIr root,
    required Map<String, List<PolymorphicField>> fields,
    Map<String, List<Method>> extraMethods = const {},
    Map<String, List<Field>> extraFields = const {},
    bool includeSentinelDeclarations = true,
  }) {
    final specs = <Spec>[];
    // The parent comes from the TRAVERSAL, not from `node.superTypes`: the
    // hierarchy the emitter is walking is the authority on "nearest sealed
    // ancestor", and a caller's superTypes list may be a subset of it.
    //
    // The ROOT's walk is seeded with its own resolved `superTypes` (issue
    // #278): a cross-library leaf emitted as its own library's root still
    // `extends` the base generated in the other library. A normal hierarchy
    // root has empty `superTypes`, so this seed is empty there and the
    // traversal stays the sole authority for every descendant.
    void walk(ZorphyNodeIr node, List<ZorphyNodeIr> ancestors) {
      // A composite identity's key TYPE is declared once, on the hierarchy
      // root, as a record typedef in component order (zorphy#997). Every node
      // below the root parameterizes `ZorphyEntityBase` with the same name, so
      // the record is the hierarchy's single identity type.
      if (node.isSealedRoot &&
          node.archetype == ArchetypeKind.entity &&
          node.principalKeyFields.length > 1) {
        specs.add(_keyTypeDef(node, fields));
      }
      // A concrete leaf's inherited-field union is needed by BOTH the class
      // spec and its carrier pair, so compute it once here and hand it to each
      // (review finding on #436: the union was built twice per leaf).
      final allFields = node.isConcreteLeaf
          ? _withInheritedFields(
              node,
              fields[node.className] ?? const <PolymorphicField>[],
              fields,
            )
          : null;
      specs.add(
        _classSpec(
          node,
          fields,
          ancestors,
          extraMethods: extraMethods[node.className] ?? const [],
          extraFields: extraFields[node.className] ?? const [],
          allFields: allFields,
        ),
      );
      // A concrete leaf's `copyWith` getter names its carrier pair, so the
      // pair is emitted right after the leaf (issue #432).
      if (node.isConcreteLeaf) {
        specs.addAll(copyWithCarrierSpecs(node, allFields!));
      }
      for (final child in node.directSubTypes) {
        // Issue #231: a child is pruned only when it cannot NAME its parent —
        // a generic parent needs every type parameter bound in the `extends`
        // clause, and the child binds them with its own parameters, so the
        // arities must match. A matching-arity child is emitted WITH its type
        // parameters (`class SliceData<T> extends AsyncSlice<T>`); a
        // non-matching one (and its subtree) stays pruned, because the parent
        // class it would extend does not exist in the generated library.
        if (!isEmittableChild(child, node)) continue;
        walk(child, [node, ...ancestors]);
      }
    }

    walk(root, root.superTypes);
    return _emitter.emitSpecs([
      if (includeSentinelDeclarations) ..._sentinelDeclarations(),
      ...specs,
    ]);
  }

  /// Emits a single node, without its subtree or its ancestors.
  ///
  /// Useful for a caller that owns the traversal (a generator visiting one
  /// class element at a time) and for a test that pins one class's shape.
  /// Because no ancestors are supplied, the emitted class has no `extends`
  /// and no inherited fields: use [emit] whenever the hierarchy matters.
  ///
  /// The returned source is self-contained: it declares the [_sentinel]
  /// constant and its [_sentinelType] class so a node with a nullable field
  /// compiles on its own. Both are library-private, so a caller that combines
  /// SEVERAL [emitNode] fragments into ONE library must emit those two
  /// declarations once, not once per fragment — emit them from a single node
  /// (or call [emit]) and concatenate only the class specs of the rest.
  String emitNode({
    required ZorphyNodeIr node,
    required List<PolymorphicField> fields,
  }) {
    return _emitter.emitSpecs([
      ..._sentinelDeclarations(),
      if (node.isSealedRoot &&
          node.archetype == ArchetypeKind.entity &&
          node.principalKeyFields.length > 1)
        _keyTypeDef(node, {node.className: fields}),
      _classSpec(node, {node.className: fields}, const []),
      if (node.isConcreteLeaf)
        ...copyWithCarrierSpecs(node, fields, includeSuperInterface: false),
    ]);
  }

  /// The `typedef <Root>Key = (…);` of a composite identity (zorphy#997).
  ///
  /// A Dart record is the whole key type: structural equality, a stable
  /// `hashCode`, `const` construction and canonical encoding come with it, so
  /// no generated key class is needed. Fields are named and ordered exactly as
  /// the annotation declared the key, and each carries its declared type
  /// (nullability included) so a partial or ill-typed key is a compile error.
  TypeDef _keyTypeDef(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final components = [
      for (final key in node.principalKeyFields)
        '${_keyComponentType(node, fields, key, includeNullability: true)} $key',
    ];
    return TypeDef((t) {
      t.name = '${node.cleanName}Key';
      // A record type is not a `TypeReference` code_builder can decompose: its
      // `symbol` is emitted verbatim, so the parentheses and commas survive
      // even when a component is generic (`List<String>`).
      t.definition = TypeReference(
        (r) => r.symbol = '({${components.join(', ')}})',
      );
    });
  }
  // ── Class shape ───────────────────────────────────────────────────

  Class _classSpec(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
    List<ZorphyNodeIr> ancestors, {
    List<Method> extraMethods = const [],
    List<Field> extraFields = const [],
    List<PolymorphicField>? allFields,
  }) {
    final ownFields = fields[node.className] ?? const <PolymorphicField>[];
    // A leaf redeclares its inherited fields (`@override final String id;`),
    // so its field list is the union of its own and every ancestor's, nearest
    // last. The root has no ancestors and keeps just its own. A caller that
    // already computed the union for the leaf's carrier pair (the `emit` walk)
    // passes it in, so the inherited-field union is built once per leaf, not
    // twice (review finding on #436).
    final resolvedAllFields =
        allFields ??
        (node.isConcreteLeaf
            ? _withInheritedFields(node, ownFields, fields)
            : ownFields);
    final isEntity = node.archetype == ArchetypeKind.entity;
    // Computed once: the same reference is emitted on `implements` and seeded
    // into the declared-interface dedupe set, so the two can never drift.
    final base = _archetypeBase(node, fields);

    return Class((c) {
      c.name = node.cleanName;

      // Issue #231: the node's declared type parameters (bounds included)
      // reach the generated class, so a generic root and its leaves compile:
      // `sealed class AsyncSlice<T>` and `final class SliceData<T>`.
      for (final parameter in node.typeParameters) {
        c.types.add(genericParameterSpec(parameter));
      }

      if (node.isConcreteLeaf) {
        c.modifier = ClassModifier.final$;
        // The nearest ancestor is the superclass; `ancestors` is nearest-first.
        if (ancestors.isNotEmpty) {
          c.extend = referType(_superTypeName(ancestors.first, node));
        }
        // The archetype base is the v3 marker: `ZorphyEntityBase<Id>` for an
        // entity hierarchy, `ZorphyValueBase` for a value one. It is what a
        // consumer bounds a type parameter by; the `$Name` interfaces the v2
        // generator emitted are gone in v3.
        c.implements.add(base);
        // The wire capability is declared HERE, not on the marker: a member
        // on the marker breaks every part generated before it (#1041). Every
        // emitted class has a `toWire` (the codec's, or `satisfyWire`'s for a
        // pruned dispatch node), so the opt-in is always satisfiable.
        c.implements.add(referType(wireCapability));
      } else {
        // Roots and intermediates are `sealed`: Dart 3 forbids a subtype
        // outside the library, which is exactly the closed hierarchy the
        // archetypes describe.
        c.sealed = true;
        // An intermediate extends its nearest sealed ancestor for the same
        // reason a leaf does — without the edge it is not a subtype of the
        // root, and a leaf's `extends Intermediate` would not make it one
        // either. Only the ROOT has no ancestor and therefore no superclass.
        if (ancestors.isNotEmpty) {
          c.extend = referType(_superTypeName(ancestors.first, node));
        }
        c.implements.add(base);
        c.implements.add(referType(wireCapability));
      }

      // A NON-`$` interface the spec declared (`Exception`, `Comparable<int>`)
      // is part of the generated class's contract, exactly as it is for an
      // intent (#864). `HierarchyResolver` carries the clause verbatim on
      // [ZorphyNodeIr.declaredInterfaces]; the archetype hierarchy interfaces
      // are already lowered to the generated names, so only the plain ones
      // are re-declared here. An ancestor that already declared one satisfies
      // it for its subtypes, so it is not repeated on the leaf.
      final takenInterfaces = <String>{
        base.symbol!,
        wireCapability,
        for (final ancestor in ancestors) ...ancestor.declaredInterfaces,
      };
      for (final declared in node.declaredInterfaces) {
        if (takenInterfaces.add(declared)) c.implements.add(refer(declared));
      }

      // A member redeclared from an ancestor overrides that ancestor's
      // abstract declaration; one the node introduces does not, and marking
      // it `@override` is an analyzer error.
      final inheritedNames = {
        for (final ancestor in ancestors)
          for (final field
              in fields[ancestor.className] ?? const <PolymorphicField>[])
            field.name,
      };
      if (node.isConcreteLeaf) {
        for (final field in resolvedAllFields) {
          c.fields.add(
            Field((f) {
              f.name = field.name;
              // `emittedType`, not `type`: a field declared
              // `PolymorphicField(type: 'String', isNullable: true)` is a
              // `String?`, and emitting `String` makes its own `copyWith`
              // cast invalid.
              f.type = referType(_lowerType(field.emittedType));
              f.modifier = FieldModifier.final$;
              if (inheritedNames.contains(field.name)) {
                f.annotations.add(refer('override'));
              }
            }),
          );
        }
        final specConst = _specConstConstructor(node, resolvedAllFields);
        if (specConst != null) c.constructors.add(specConst);
        c.constructors.add(_fromTrustedConstructor(node, resolvedAllFields));
        // A no-arg constructor can only exist when every final field has an
        // initializer, i.e. when the leaf declares none.
        if (resolvedAllFields.isEmpty) c.constructors.add(_constConstructor());
        c.methods.addAll(_valueMethods(node, resolvedAllFields, isEntity));
      } else {
        // A sealed root/intermediate declares the contract as abstract
        // getters and supplies the `const` primary constructor subclasses
        // chain to.
        c.constructors.add(_constConstructor());
        for (final field in ownFields) {
          c.methods.add(
            Method((m) {
              m.type = MethodType.getter;
              m.name = field.name;
              m.returns = referType(_lowerType(field.emittedType));
              if (inheritedNames.contains(field.name)) {
                m.annotations.add(refer('override'));
              }
            }),
          );
        }
        // Issue #271: a union ROOT re-emits its redirecting variant factories
        // and forwards the user statics / body factories the source declared.
        // A name that collides with a member the root already has (a user
        // member, fromWire/toWire, descriptor, lenses) is skipped and named in
        // the log — the same convention the descriptor emitter uses.
        if (node.isUnion && node.isSealedRoot) {
          _emitVariantFactories(c, node, fields);
          _emitUserMembers(c, node, fields);
        }
      }

      // A getter the source COMPUTED (a body, not a stored field) is emitted
      // verbatim (issue #972): it is the variant's documented invariant and
      // satisfies an ancestor's abstract declaration without becoming a
      // constructor parameter or a wire key. No parameters and no generic
      // parameters exist on a getter, so the body is the whole signature.
      for (final getter in node.computedGetters) {
        c.methods.add(
          Method((m) {
            m.type = MethodType.getter;
            m.name = getter.name;
            if (getter.returnType != null) {
              m.returns = referType(_lowerType(getter.returnType!));
            }
            if (inheritedNames.contains(getter.name)) {
              m.annotations.add(refer('override'));
            }
            m.lambda = getter.bodyIsLambda;
            m.body = Code(getter.bodySource);
          }),
        );
      }

      // The principal key is DEFINED on the root and inherited by every
      // subtype, so the getter is emitted once, where the identifier is
      // declared. It runs for EVERY sealed entity root — including a
      // standalone root that is also a concrete leaf (which takes the leaf
      // branch above) — and the `isSealedRoot` guard keeps descendant leaves
      // from redeclaring it.
      final keyFields = node.principalKeyFields;
      if (isEntity && node.isSealedRoot && keyFields.isNotEmpty) {
        c.methods.add(
          Method((m) {
            m.type = MethodType.getter;
            m.name = 'principalKey';
            m.returns = referType(_principalKeyType(node, fields));
            // NOT `@override`: `ZorphyEntityBase<Id>` is a pure marker that
            // declares no members, so there is nothing to override. The
            // getter is the archetype's documented contract, not an
            // inherited member.
            m.lambda = true;
            // A SCALAR identity is its own value; a COMPOSITE one is the ordered
            // field name → value map, which is exactly the transport metadata a
            // patch envelope carries (issue #843).
            m.body = Code(_principalKeyBody(keyFields));
          }),
        );
      }

      // Members owned by another emitter (the boundary codec's
      // `fromWire`/`toWire`, #223; the lens registry's static `lenses`, #230)
      // land inside this class, after the value methods — a dispatch node and a
      // leaf both carry them.
      c.methods.addAll(extraMethods);
      c.fields.addAll(extraFields);
    });
  }

  /// The fields a leaf redeclares: every ancestor's, then its own, deduped by
  /// name with the leaf's declaration winning.
  ///
  /// An ancestor's field is declared in the ANCESTOR's type-parameter scope:
  /// `Root<T>` with `T get value` under `Child<U> implements Root<U>` must
  /// redeclare `final U value`, or the emitted field names a parameter that
  /// is not in scope in the child. Each ancestor's parameters are therefore
  /// substituted positionally into the leaf's own (the same binding
  /// [_superTypeName] establishes in the `extends` clause).
  List<PolymorphicField> _withInheritedFields(
    ZorphyNodeIr node,
    List<PolymorphicField> ownFields,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final byName = <String, PolymorphicField>{};
    final leafParameters = bareParameterNames(node.typeParameters);
    // Ancestors farthest-first, so a nearer declaration overwrites a farther
    // one and the leaf's own list overwrites everything above it.
    for (final ancestor in node.superTypes.reversed) {
      final ancestorParameters = bareParameterNames(ancestor.typeParameters);
      for (final field
          in fields[ancestor.className] ?? const <PolymorphicField>[]) {
        // A member this leaf (or an ancestor between it and the declaration)
        // computes as a getter is not stored here (issue #972): the generated
        // getter satisfies the ancestor's abstract declaration instead.
        if (node.isComputedMember(field.name)) continue;
        byName[field.name] = substituteFieldScope(
          field,
          ancestorParameters,
          leafParameters,
        );
      }
    }
    for (final field in ownFields) {
      byName[field.name] = field;
    }
    return byName.values.toList();
  }

  /// The marker interface every class of the hierarchy implements.
  ///
  /// The marker is chosen by the node's ARCHETYPE, not a binary entity/value
  /// test: the annotation surface has five families (`@ZorphyEntity`,
  /// `@ZorphyState`, `@ZorphyIntent`, `@ZorphyValue` and `@ZorphyUnion`, the
  /// last lowering to [ArchetypeKind.value]) and each declares its own base
  /// (`ZorphyEntityBase`, `ZorphyStateBase`, `ZorphyIntentBase`,
  /// `ZorphyValueBase`). A `@ZorphyState` hierarchy must implement
  /// `ZorphyStateBase`, or a consumer bounding `T extends ZorphyStateBase`
  /// would reject the very hierarchy it was written for — the same reason the
  /// entity base is parameterized.
  ///
  /// An entity base is parameterized with the INHERITED principal key's type,
  /// read from the field list — the same source the root's getter uses, so the
  /// two can never disagree. The non-entity hierarchies have no identity, so
  /// their bases take no type argument.
  Reference _archetypeBase(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    return switch (node.archetype) {
      ArchetypeKind.entity => referType(
        '$entityBase<${_principalKeyType(node, fields)}>',
      ),
      ArchetypeKind.state => referType(stateBase),
      ArchetypeKind.intent => referType(intentBase),
      // A `@ZorphyUnion` lowers to the value archetype but is its own family:
      // it carries [unionBase] so a consumer bounding `T extends
      // ZorphyUnionBase` accepts a variant. A plain `@ZorphyValue` keeps
      // [valueBase] (#284).
      ArchetypeKind.value => referType(node.isUnion ? unionBase : valueBase),
    };
  }

  /// The `principalKey` getter's body for [keyFields].
  ///
  /// One component reads itself; several compose the KEY RECORD that IS a
  /// composite identity (`(sellerId: sellerId, sku: sku)`) — never a
  /// `'$seller|$sku'` concatenation, which is untyped and opaque on the wire
  /// (issue #843), and since zorphy#997 never the loose component map either.
  ///
  /// The record literal is NOT `const`: its values are instance getters, so a
  /// `const` literal is a compile error (`non_constant_map_value`) — caught by
  /// the AOT probe, not by a text assertion.
  static String _principalKeyBody(List<String> keyFields) {
    if (keyFields.length == 1) return keyFields.single;
    // A composite identity is the KEY RECORD in declaration order (zorphy#997):
    // `(sellerId: sellerId, sku: sku)`. The record literal is not `const` (its
    // values are instance getters), and the key TYPE is the root's generated
    // typedef, so the getter and `ZorphyEntityBase<Id>` can never disagree.
    return '(${keyFields.map((key) => '$key: $key').join(', ')})';
  }

  /// The declared type of the principal-key field, defaulting to `String`.
  ///
  /// The key's own field is where the type comes from; when the field list is
  /// unavailable the issue's canonical identity type is the honest default.
  String _principalKeyType(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    // A composite identity is the hierarchy's generated KEY RECORD, so
    // `ZorphyEntityBase<Id>` is parameterized with that one type (zorphy#997):
    // the identity is still ONE value, just not one field.
    if (node.principalKeyFields.length > 1) return _keyTypeName(node);
    final key = node.principalKey;
    if (key == null) return 'String';
    return _keyComponentType(node, fields, key);
  }

  /// The generated key-type name of [node]'s hierarchy: the ROOT's
  /// `<Root>Key` typedef, declared once and shared by every subtype.
  static String _keyTypeName(ZorphyNodeIr node) =>
      '${(node.root ?? node).cleanName}Key';

  /// The declared type of ONE principal-key component.
  ///
  /// The key is a MEMBER of the hierarchy, nearest declaration first: a stored
  /// field or a COMPUTED getter (issue #972, which keeps the getter out of
  /// [fields]). A subtype resolves it from an ancestor, so the whole transitive
  /// chain is searched nearest-first instead of only the node's own list.
  ///
  /// [includeNullability] is on for the KEY TYPEDEF, whose component types must
  /// spell the source `?` (a record field is exactly as nullable as its
  /// getter); the scalar `principalKey` type keeps its historical non-nullable
  /// spelling.
  String _keyComponentType(
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
    String key, {
    bool includeNullability = false,
  }) {
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field
          in fields[owner.className] ?? const <PolymorphicField>[]) {
        if (field.name == key) {
          return _lowerType(
            includeNullability ? field.emittedType : field.type,
          );
        }
      }
      for (final getter in owner.computedGetters) {
        if (getter.name != key) continue;
        // An inferred getter type carries no source text; the canonical
        // identity type is the honest default.
        return getter.returnType == null
            ? 'String'
            : _lowerType(getter.returnType!);
      }
    }
    return 'String';
  }

  // ── Constructors ──────────────────────────────────────────────────

  /// `const Notification();` — the no-argument const constructor.
  ///
  /// A sealed root always gets one (a subtype chains to it through
  /// `extends`); a leaf gets one only when it declares no fields, since an
  /// uninitialized `final` field is a compile error.
  Constructor _constConstructor() {
    return Constructor((ctor) {
      ctor.constant = true;
    });
  }

  /// The spec's declared default [code], lowered into generated-library
  /// scope, or `null` when the generated class cannot resolve it.
  ///
  /// [code] is raw source from the spec's constructor (`const <$Child>[]`,
  /// `fallback`, `Tier.pro`). It is spliced into the generated class, which:
  ///  * does not re-declare the spec's own static members, so a bare
  ///    identifier naming one ([staticMemberNames]) is refused;
  ///  * generates `Child`, never `$Child`, so a `$`-prefixed reference in TYPE
  ///    position is lowered by the same token-aware rewrite every spliced
  ///    fragment gets;
  ///  * cannot prove that a `$`-prefixed reference in CALL or member position
  ///    ([archetypeMemberReference]) resolves — whether the other class got a
  ///    mirrored constructor is a decision for that class — so it is refused.
  ///
  /// Refusing is the conservative outcome: the parameter keeps the shape it
  /// has without a default (required, or nullable-optional), never a default
  /// that fails to compile.
  static String? portableConstructorDefault(
    String? code, {
    required String selfLowered,
    required Set<String> staticMemberNames,
  }) {
    if (code == null) return null;
    if (_referencesOwnStatic(code, selfLowered, staticMemberNames)) {
      return null;
    }
    // The pattern is checked over CODE only: `$Tier.` inside `r'$Tier.'` is a
    // string's contents, not an archetype reference (review finding on #1022).
    if (archetypeMemberReference.hasMatch(_codeOnly(code))) return null;
    return _rewriteVariants(code);
  }

  /// `OrderNotification.fromTrusted({required this.id, this.priority = 3, ...});`
  ///
  /// A defaulted field is OPTIONAL here and carries the spec's declared
  /// default; only a field with neither a default nor nullability stays
  /// `required` (issue #1018).
  ///
  /// A collection field (`List`/`Set`/`Map`) is DEFENSIVELY COPIED at
  /// construction, so a caller that keeps and later mutates the list/map it
  /// passed cannot change an already-built value (#284). The copy is what
  /// drops `const`: a constructor with an initializer list cannot be const, so
  /// a class with at least one collection field emits a non-const
  /// `fromTrusted`, while a scalar-only class keeps the const form.
  ///
  /// The parameters live in [Constructor.optionalParameters] with `named` +
  /// `required` set, because code_builder renders `{…}` only for optional
  /// parameters — `requiredParameters` always renders positionally.
  Constructor _fromTrustedConstructor(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
  ) {
    final hasCollection = fields.any(
      (field) => _collectionType(field.emittedType) != null,
    );
    return Constructor((ctor) {
      ctor.name = 'fromTrusted';
      ctor.constant = !hasCollection;
      for (final field in fields) {
        final defaultValue = portableConstructorDefault(
          field.constructorDefault,
          selfLowered: node.cleanName,
          staticMemberNames: field.staticMemberNames,
        );
        final snapshot = _collectionSnapshot(node, field.emittedType);
        if (snapshot == null) {
          // A field-formal parameter must NOT carry its own type:
          // `required String this.id` is not Dart, `required this.id` is.
          // A NULLABLE field is optional: `required this.note` on a
          // `String?` field would reject the null it exists to allow.
          // A DEFAULTED field is optional too, carrying the spec's own
          // default: the seam still takes it explicitly when a caller has
          // one, but a config archetype instantiates with no boilerplate.
          ctor.optionalParameters.add(
            Parameter((p) {
              p.name = field.name;
              p.named = true;
              p.required = defaultValue == null && !field.isNullable;
              p.toThis = true;
              if (defaultValue != null) p.defaultTo = Code(defaultValue);
            }),
          );
          continue;
        }
        // A collection is taken as a plain parameter and snapshotted in the
        // initializer list: `items = List<String>.of(items)` for every
        // archetype but a value object, whose immutable contract gets
        // `.unmodifiable` (#1040); null-guarded for a nullable field, where an
        // explicit null stays null.
        ctor.optionalParameters.add(
          Parameter((p) {
            p.name = field.name;
            p.named = true;
            p.required = defaultValue == null && !field.isNullable;
            // Lower `$` here exactly as the storage field, `copyWith` and the
            // variant factories do: a `$`-prefixed element type would emit a
            // parameter the generated library cannot resolve (#285 review).
            p.type = referType(_lowerType(field.emittedType));
            if (defaultValue != null) p.defaultTo = Code(defaultValue);
          }),
        );
        final name = field.name;
        ctor.initializers.add(
          Code(
            field.isNullable
                ? '$name = $name == null ? null : $snapshot($name)'
                : '$name = $snapshot($name)',
          ),
        );
      }
    });
  }

  /// `const ZfaRoute({required this.path, this.middleware = const <Type>[]});`
  /// — the spec's OWN `const` unnamed constructor, mirrored (issue #823).
  ///
  /// `fromTrusted` is the boundary seam: it takes every field, requires every
  /// non-nullable field that carries no default, and snapshots each
  /// collection, which is what makes it non-`const` for a class holding one. An archetype that must live in a
  /// CONST context — a Dart annotation, a `const` default, a const-evaluated
  /// field — needs the constructor the spec declared instead, so this mirrors
  /// that parameter list verbatim: same names, same order, same requiredness,
  /// same defaults.
  ///
  /// The parameters are FIELD FORMALS (`this.middleware`), so nothing is
  /// snapshotted and `const` survives: a const list literal is immutable
  /// already, which is why a CONST call site cannot hand this constructor a
  /// mutable list by accident. A plain, non-`const` call is a different
  /// matter — it aliases the caller's collection rather than copying it — so
  /// the emitted constructor carries a doc comment naming `fromTrusted` as
  /// the snapshotting entry point.
  ///
  /// Emitted only when the list can initialize the whole class — every
  /// parameter names a field and every field has a parameter. A partial list
  /// would leave an uninitialized `final` (a compile error) and a parameter
  /// that names no field has no storage to initialize, so either shape keeps
  /// today's output: the class falls back to `fromTrusted` alone. A fieldless
  /// class is skipped for the same reason in reverse — `const X();` already
  /// exists, and mirroring `const $X()` would declare it twice.
  ///
  /// The carry is SIGNATURE ONLY. `HierarchyResolver` already refuses a
  /// declaration whose initializers (asserts included) state an invariant or
  /// a transform this constructor cannot reproduce, a redirecting factory
  /// whose target's checks would not travel, a default naming one of the spec
  /// class's own static members (the generated class does not re-declare
  /// them), and a default naming a member of another archetype (whether THAT
  /// class got a mirror is decided per class, not knowable here). A default's
  /// `$Child` type references lower to the generated `Child` like every other
  /// spliced fragment: the generated class does not implement `$Child`, so
  /// `const <$Child>[]` left verbatim would not type-check against the field
  /// it initializes.
  Constructor? _specConstConstructor(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
  ) {
    final params = node.constConstructorParams;
    if (params == null || fields.isEmpty) return null;
    final fieldNames = {for (final field in fields) field.name};
    if (params.length != fieldNames.length) return null;
    for (final param in params) {
      if (!fieldNames.contains(param.name)) return null;
    }
    return Constructor((ctor) {
      ctor.constant = true;
      ctor.docs.addAll(const [
        '/// Mirrors the spec constructor, so a caller can build this value',
        '/// where a constant is required — an annotation, a `const` default.',
        '///',
        '/// The parameters are FIELD FORMALS: no collection field is copied, so',
        "/// a mutable collection handed here becomes this value's contents.",
        '/// Pass an immutable collection, or use [fromTrusted], which snapshots',
        '/// every collection it is handed.',
      ]);
      for (final param in params) {
        final parameter = Parameter((spec) {
          spec.name = param.name;
          // A field formal MUST NOT carry its own type: `required String
          // this.path` is not Dart, `required this.path` is.
          spec.toThis = true;
          spec.named = param.isNamed;
          // `required` is a NAMED-parameter keyword; a required POSITIONAL
          // parameter is expressed by living in `requiredParameters`.
          spec.required = param.isNamed && param.isRequired;
          final defaultValue = param.defaultValue;
          if (defaultValue != null) {
            // The token-aware `$`-lowering every spliced fragment gets: the
            // generated class is `Child`, never `$Child` (see the doc above).
            spec.defaultTo = Code(_rewriteVariants(defaultValue));
          }
        });
        if (param.isNamed || !param.isRequired) {
          ctor.optionalParameters.add(parameter);
        } else {
          ctor.requiredParameters.add(parameter);
        }
      }
    });
  }

  /// Whether [field]'s declared type is one of [node]'s own type parameters
  /// (`P data`, `T value`), optionally nullable.
  ///
  /// A type parameter is opaque to the emitter, so such a field MAY hold a
  /// `List`/`Set`/`Map` at runtime — and a snapshotted or caller-built
  /// collection is a different instance on every value. Comparing it with
  /// `==` then compares identities and `value == value.copyWith()` fails for
  /// a `Map` payload (#294) — the same defect #285 fixed for DECLARED
  /// collections, resurfacing through a generic. Those fields route through
  /// the shared `zorphyCollectionEquals` runtime helper, which falls back to
  /// for a non-collection.
  static bool _isTypeParameterField(ZorphyNodeIr node, PolymorphicField field) {
    var bare = _lowerType(field.emittedType).trim();
    if (bare.endsWith('?')) bare = bare.substring(0, bare.length - 1).trim();
    if (bare.isEmpty) return false;
    return node.typeParameters.any((parameter) {
      final name = parameter
          .split(RegExp(r'\s+(extends|super|in)\b'))
          .first
          .trim();
      return name == bare;
    });
  }

  /// Whether [field]'s `==`/`hashCode` must go through the dynamic collection
  /// helpers: a declared collection, or a type-parameter-typed field.
  static bool _comparesByContent(ZorphyNodeIr node, PolymorphicField field) =>
      _collectionType(field.emittedType) != null ||
      _isTypeParameterField(node, field);

  /// The bare collection type of [emittedType] (`List<String>`,
  /// `Map<String, int>`), outer nullable suffix removed, or `null` when the
  /// type is not a `List`/`Set`/`Map`.
  ///
  /// The element/value arguments are kept verbatim (`Map<String, int>`), so a
  /// snapshot built on this type copies against the declared field. Two
  /// normalizations matter:
  /// * `$`-prefixed generator declarations are lowered, exactly like the
  ///   storage field, `copyWith` and the `fromTrusted` parameter — otherwise
  ///   `List<$Address>` names a type that does not exist (#285 review).
  /// * only the OUTER nullable suffix is removed. Inner `?` markers belong to
  ///   the element type (`List<String?>`, `Map<String, int?>`) and must survive,
  ///   or the copy cannot accept its own declared parameter (#285 review).
  static String? _collectionType(String emittedType) {
    var bare = _lowerType(emittedType).trim();
    if (bare.endsWith('?')) {
      bare = bare.substring(0, bare.length - 1).trim();
    }
    if (bare.startsWith('List<') && bare.endsWith('>')) return bare;
    if (bare.startsWith('Set<') && bare.endsWith('>')) return bare;
    if (bare.startsWith('Map<') && bare.endsWith('>')) return bare;
    return null;
  }

  /// The snapshot expression for a collection field of [emittedType]
  /// (`List<String>.of`, `Map<String, int>.unmodifiable`, …): the constructor
  /// [_collectionType] names, suffixed with the archetype's copy policy, or
  /// `null` when the type is not a `List`/`Set`/`Map`.
  static String? _collectionSnapshot(ZorphyNodeIr node, String emittedType) {
    final bare = _collectionType(emittedType);
    if (bare == null) return null;
    // A VALUE object is documented immutable, so its collection fields are
    // snapshotted into an UNMODIFIABLE copy: `Map.of` copies but stays
    // mutable, which let `value.headers['x'] = 'y'` mutate an already-built
    // value (issue #1040). Every other archetype keeps #284's mutable
    // defensive copy.
    return node.archetype == ArchetypeKind.value
        ? '$bare.unmodifiable'
        : '$bare.of';
  }

  // ── Union root: variant factories & user members (#271) ───────────

  /// The names a union root already declares, so a forwarded member never
  /// collides with an existing one (issue #271 §3.4): the abstract getters and
  /// the members another emitter splices in (`fromWire`, `toWire`,
  /// `descriptor`, `lenses`, `resolvePath`). The user members and variant
  /// factories being emitted are NOT in this set — each emitter adds the names
  /// it has already emitted so a later one skips a collision.
  Set<String> _rootBaseNames(
    ZorphyNodeIr node,
    List<PolymorphicField> ownFields,
  ) {
    return <String>{
      for (final field in ownFields) field.name,
      // A computed getter is a member the root carries too (issue #972), so a
      // forwarded factory or static may not take its name.
      for (final getter in node.computedGetters) getter.name,
      'fromWire',
      'toWire',
      'descriptor',
      'lenses',
      'resolvePath',
    };
  }

  /// Emits one variant factory per variant onto the sealed root
  /// (issue #271 §3.1):
  /// `const factory AppFailure.network({...}) = NetworkFailure.fromTrusted;`.
  ///
  /// The parameter list is the SOURCE factory's own declaration (#290) —
  /// names, requiredness and defaults exactly as written — so the author's
  /// `bool isRetryable = false` stays optional instead of being re-derived
  /// from the variant's fields, where every non-nullable field would turn
  /// `required`. Only an IR built without the analyzer element (empty
  /// [ZorphyVariantFactoryIr.parameters]) falls back to the field-derived list.
  ///
  /// Dart constrains a REDIRECTING factory to the target's exact signature and
  /// forbids defaults on it (`default_value_in_redirecting_factory_constructor`,
  /// `redirect_to_invalid_function_type`), and a `const` redirect must target
  /// a `const` constructor. So the emitted shape is decided per variant:
  ///
  /// - **redirect** when the declaration is already the target's signature —
  ///   every parameter named, no defaults — AND the target's `fromTrusted` is
  ///   const; this keeps `const AppFailure.timeout(...)` and Dart 3
  ///   dot-shorthand (`.timeout(...)`) working;
  /// - **body factory** otherwise — `factory AppFailure.network({...}) =>
  ///   NetworkFailure.fromTrusted(...)` forwarding every declared parameter to
  ///   the field of the same name. A declared default, a positional
  ///   declaration, or a collection field (which makes `fromTrusted`
  ///   non-const, #284) each take this path.
  ///
  /// A factory whose name collides with a member the root already has (an
  /// abstract getter, a codec/lens/descriptor member, or a user member) is
  /// skipped and named in the log.
  void _emitVariantFactories(
    ClassBuilder c,
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final taken = _rootBaseNames(node, fields[node.className] ?? const []);
    // A variant factory may not shadow a user member the root also forwards.
    for (final member in node.userMembers) {
      if (member.name.isNotEmpty) taken.add(member.name);
    }
    for (final factory in node.variantFactories) {
      if (factory.name.isEmpty) continue;
      if (!taken.add(factory.name)) {
        _logSkipped(node, factory.name);
        continue;
      }
      final variant = _variantNode(node, factory.variantClassName);
      final variantFields = variant == null
          ? const <PolymorphicField>[]
          : _withInheritedFields(
              variant,
              fields[variant.className] ?? const [],
              fields,
            );
      // `fromTrusted` is const unless a collection field is snapshotted in
      // its initializer list — the same predicate _fromTrustedConstructor uses.
      final targetIsConst = !variantFields.any(
        (field) => _collectionType(field.emittedType) != null,
      );
      final targetSymbol =
          '${_lowerType(factory.variantClassName)}.fromTrusted';
      c.constructors.add(
        Constructor((ctor) {
          ctor.factory = true;
          ctor.name = factory.name;
          if (!factory.hasDeclaredParameters) {
            // No analyzer element behind the IR: the field-derived list is the
            // only shape available, and it is redirect-compatible by design.
            ctor.constant = targetIsConst;
            for (final field in variantFields) {
              ctor.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  p.required = !field.isNullable;
                  p.type = referType(_lowerType(field.emittedType));
                }),
              );
            }
            ctor.redirect = refer(targetSymbol);
            return;
          }
          // A redirect INFERS its parameter defaults from the target, which is
          // the only reason a declaration like `b({String p}) = $B` against
          // `const $B({this.p = 'bp'})` is legal Dart (a non-nullable optional
          // named parameter must be `required` or defaulted). A body factory
          // has no target to infer from, so the re-emitted declaration would
          // be `missing_default_value_for_parameter`. Carry the leaf's own
          // default onto the parameter — the exact value the redirect inferred
          // (#607). This applies to a NULLABLE optional parameter too: a
          // `String? q` the declaration leaves default-less would otherwise
          // forward `null` and silently drop the leaf's `q = 'bq'` default, so
          // it carries the same signature default (an explicit `q: null` stays
          // valid — a signature default applies only when the argument is
          // omitted). A non-empty inferredDefaults set always routes to the
          // body factory below, so none of these defaults is ever emitted on a
          // redirect (Dart rejects an explicit default on a redirecting
          // factory).
          final inferredDefaults = {
            for (final p in factory.parameters)
              if (p.isNamed &&
                  !p.isRequired &&
                  p.defaultValue == null &&
                  p.type != null &&
                  variantFields.any(
                    (f) => f.name == p.name && f.constructorDefault != null,
                  ))
                p.name: _defaultOrReject(
                  variantFields
                      .firstWhere((f) => f.name == p.name)
                      .constructorDefault!,
                  _lowerType(factory.variantClassName),
                  p.name,
                  variantFields
                      .firstWhere((f) => f.name == p.name)
                      .staticMemberNames,
                ),
          };
          final (required, optional) = _splitParams(
            factory.parameters,
            inferredDefaults: inferredDefaults,
          );
          ctor.requiredParameters.addAll(required);
          ctor.optionalParameters.addAll(optional);
          // A redirecting factory must ACCEPT EVERY required parameter of its
          // target. `fromTrusted` declares one named parameter per leaf field
          // (required unless the field is nullable), so a declaration that
          // omits a (defaulted) field — e.g.
          // `network({required String message}) = $NetworkFailure` where the
          // variant also has `this.code = 'unknown'` — would emit
          // `redirect_to_invalid_function_type`. Compare the declaration with
          // the COMPLETE target signature, not just its own shape (#291).
          //
          // The converse holds too (#607): a parameter the target declares
          // `required` must be `required` on the redirect as well. A declared
          // optional `b({String p})` against a `required this.p` target passes
          // a names-only check and still produces the same compile error, so
          // the mismatch routes to the body factory.
          final targetFieldNames = {
            for (final field in variantFields) field.name,
          };
          final targetRequiredNames = {
            for (final field in variantFields)
              if (!field.isNullable) field.name,
          };
          final declaredNames = {for (final p in factory.parameters) p.name};
          final declaredRequiredNames = {
            for (final p in factory.parameters)
              if (p.isRequired || p.defaultValue != null) p.name,
          };
          // A redirecting factory cannot carry an explicit default (Dart's
          // `default_value_in_redirecting_factory`), so an inferred default —
          // on a non-nullable OR a nullable optional parameter — must take the
          // body path. Only a declaration with NO inferred default and only
          // required target-compatible parameters stays a `const` redirect.
          final redirectCompatible =
              inferredDefaults.isEmpty &&
              targetIsConst &&
              !factory.parameters.any(
                (p) => p.defaultValue != null || !p.isNamed,
              ) &&
              targetRequiredNames.every(declaredNames.contains) &&
              declaredNames.every(targetFieldNames.contains) &&
              targetRequiredNames.every(declaredRequiredNames.contains);
          if (redirectCompatible) {
            ctor.constant = true;
            ctor.redirect = refer(targetSymbol);
            return;
          }

          // Body factory: forward each declared parameter to the TARGET FIELD
          // it binds, not to a same-named parameter. A positional declaration
          // binds by position (`ready(String input) = $Ready` against
          // `const $Ready(this.value)` becomes `value: input`), while a named
          // declaration binds by its own name (#291).
          final forwarded = <String>[];
          final supplied = <String>{};
          var positionalIndex = 0;
          for (final p in factory.parameters) {
            final targetName = p.isNamed
                ? p.name
                : positionalIndex < variantFields.length
                ? variantFields[positionalIndex].name
                : p.name;
            if (!p.isNamed) positionalIndex++;
            forwarded.add('$targetName: ${p.name}');
            supplied.add(targetName);
          }
          // Required target fields the source declaration omitted still need a
          // value — the author's own field-formal default is the right one.
          // `idle()` against `const $Idle({this.count = 0})` becomes
          // `Idle.fromTrusted(count: 0)` instead of a field-derived
          // `idle({required int count})` (#291).
          for (final field in variantFields) {
            if (field.isNullable ||
                field.constructorDefault == null ||
                supplied.contains(field.name)) {
              continue;
            }
            forwarded.add(
              '${field.name}: '
              '${_defaultOrReject(field.constructorDefault!, _lowerType(factory.variantClassName), field.name, field.staticMemberNames)}',
            );
          }
          ctor.lambda = true;
          ctor.body = Code('$targetSymbol(${forwarded.join(', ')})');
        }),
      );
    }
  }

  /// Forwards the user-declared static methods and body factory constructors
  /// onto the sealed root (issue #271 §3.2), with every `$Variant` identifier
  /// rewritten to `Variant`. The signature is rebuilt from structured IR; the
  /// body is spliced through a `code_builder` `Code` (never a `StringBuffer`).
  void _emitUserMembers(
    ClassBuilder c,
    ZorphyNodeIr node,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final taken = _rootBaseNames(node, fields[node.className] ?? const []);
    // The generated leaf's `fromTrusted` is the retargeting destination for
    // `$Variant(...)` calls in forwarded bodies (#293). Keep its field order
    // and source defaults so positional args and omitted fields can be bound
    // correctly (#291).
    final variantShapes = <String, List<PolymorphicField>>{
      for (final name in node.variantsWithoutFromTrusted)
        name: _variantFieldsFor(node, name, fields),
    };
    // A user member is the author's OWN declaration and always survives (issue
    // #271 §3.4 makes the GENERATED factory yield to it, never the reverse); it
    // only yields to a member the root already carries from another emitter.
    for (final member in node.userMembers) {
      // An unnamed body factory (`factory $Root() { ... }`) normalizes to the
      // empty name (issue #468). A sealed union root already carries the
      // generated `const Root();` from `_constConstructor()`, so emitting the
      // forwarded body factory too would declare two unnamed constructors —
      // invalid Dart. Skip it with the same diagnostic every other collision
      // uses, rather than silently dropping the author's factory.
      if (member.isFactory && member.name.isEmpty) {
        _logSkippedUnnamedFactory(node);
        continue;
      }
      if (member.name.isNotEmpty && !taken.add(member.name)) {
        _logSkipped(node, member.name);
        continue;
      }
      final body = _rewriteVariants(
        member.bodySource,
        variantShapes: variantShapes,
      );
      final (required, optional) = _splitParams(member.parameters);
      if (member.isFactory) {
        c.constructors.add(
          Constructor((ctor) {
            ctor.factory = true;
            if (member.name.isNotEmpty) ctor.name = member.name;
            ctor.requiredParameters.addAll(required);
            ctor.optionalParameters.addAll(optional);
            ctor.lambda = member.bodyIsLambda;
            ctor.body = Code(body);
          }),
        );
      } else {
        c.methods.add(
          Method((m) {
            m.static = true;
            m.name = member.name;
            if (member.returnType != null) {
              m.returns = referType(_lowerType(member.returnType!));
            }
            for (final parameter in member.typeParameters) {
              m.types.add(genericParameterSpec(parameter));
            }
            m.requiredParameters.addAll(required);
            m.optionalParameters.addAll(optional);
            m.lambda = member.bodyIsLambda;
            m.body = Code(body);
          }),
        );
      }
    }
  }

  /// Splits [parameters] into the positional [required] and the [optional]
  /// lists code_builder renders as `(a, b)` and `{...}` / `[...]`. Shared by
  /// the forwarded user members and the variant factories, so a declared
  /// default value (`bool isRetryable = false`) survives both paths.
  ///
  /// [inferredDefaults] supplies a default for a parameter the source left
  /// default-less (#607): the redirect a `= $Variant` declaration relied on
  /// inferred it from the target, and a body factory must carry it explicitly.
  (List<Parameter>, List<Parameter>) _splitParams(
    List<ZorphyUserParamIr> parameters, {
    Map<String, String> inferredDefaults = const {},
  }) {
    final required = <Parameter>[];
    final optional = <Parameter>[];
    for (final p in parameters) {
      final parameter = Parameter((spec) {
        spec.name = p.name;
        if (p.type != null) spec.type = referType(_lowerType(p.type!));
        if (p.isNamed) {
          spec.named = true;
          spec.required = p.isRequired;
        }
        final inferred = inferredDefaults[p.name];
        if (p.defaultValue != null) {
          spec.defaultTo = Code(p.defaultValue!);
        } else if (inferred != null) {
          spec.defaultTo = Code(inferred);
        }
      });
      (p.isOptionalPositional || p.isNamed ? optional : required).add(
        parameter,
      );
    }
    return (required, optional);
  }

  /// The variant leaf named [variantClassName] (`$NetworkFailure`) at or below
  /// [node], or `null` when the IR does not carry it (a cross-library target
  /// the resolver pruned) — the factory is then emitted with no parameters,
  /// which is still a legal redirect to a no-arg `fromTrusted`.
  ZorphyNodeIr? _variantNode(ZorphyNodeIr node, String variantClassName) {
    // `allConcreteLeaves` is itself derived from `directSubTypes`, so one
    // recursive walk visits every candidate exactly once (review nit #281).
    for (final child in node.directSubTypes) {
      if (child.className == variantClassName) return child;
      final nested = _variantNode(child, variantClassName);
      if (nested != null) return nested;
    }
    return null;
  }

  /// The fields a variant's generated `fromTrusted` accepts, in declaration
  /// order with inherited fields included — the shape a `$Variant(...)` call
  /// in a forwarded body is retargeted to (#291).
  List<PolymorphicField> _variantFieldsFor(
    ZorphyNodeIr node,
    String cleanName,
    Map<String, List<PolymorphicField>> fields,
  ) {
    ZorphyNodeIr? find(ZorphyNodeIr current) {
      if (current.cleanName == cleanName) return current;
      for (final child in current.directSubTypes) {
        final hit = find(child);
        if (hit != null) return hit;
      }
      return null;
    }

    final variant = find(node);
    if (variant != null) {
      return _withInheritedFields(
        variant,
        fields[variant.className] ?? const [],
        fields,
      );
    }
    // A cross-library variant may be absent from this hierarchy's walk; fall
    // back to the fields map keyed by its declared (prefixed) name.
    for (final entry in fields.entries) {
      if (entry.key.replaceAll(r'$', '') == cleanName) return entry.value;
    }
    return const <PolymorphicField>[];
  }

  /// Rewrites every `$Variant` identifier in [source] to `Variant` — the same
  /// `$`-lowering every other generator applies, so a forwarded member body
  /// that names `$NetworkFailure` or `$AppFailure` compiles against the
  /// generated classes.
  ///
  /// The rewrite is TOKEN-AWARE: only real identifier tokens lose their `$`.
  /// `$` characters inside string literals (interpolation, raw strings,
  /// escapes) and comments are copied verbatim. A raw `replaceAll(r'$', '')`
  /// silently corrupted `'cost: $amount'` and `r'$raw'` (issue #281 review).
  ///
  /// [variantShapes] holds the fields (in declaration order, with the source
  /// field-formal defaults) of the union's variants whose SOURCE has no
  /// `fromTrusted` (issue #293). A `$Variant(...)` CONSTRUCTOR invocation of
  /// one of those is retargeted to the generated leaf's trusted constructor:
  /// positional arguments are bound to the target field names, omitted fields
  /// that had a source default are supplied, and type arguments are placed
  /// before `.fromTrusted` (#291). A `$Variant.x` member access, a `$Variant`
  /// type position, a switch OBJECT PATTERN, or a variant that declares
  /// `fromTrusted` keeps the plain lowering — only the call shape is rewritten.
  static String _rewriteVariants(
    String source, {
    Map<String, List<PolymorphicField>> variantShapes = const {},
  }) {
    final result = <String>[];
    var i = 0;
    while (i < source.length) {
      final code = source.codeUnitAt(i);

      // Comments are prose: a `$` in them is never an identifier.
      if (code == 0x2f /* / */ && i + 1 < source.length) {
        final next = source.codeUnitAt(i + 1);
        if (next == 0x2f) {
          final end = _endOfLineComment(source, i + 2);
          result.add(source.substring(i, end));
          i = end;
          continue;
        }
        if (next == 0x2a) {
          final end = _endOfBlockComment(source, i + 2);
          result.add(source.substring(i, end));
          i = end;
          continue;
        }
      }

      // Skip the WHOLE string literal, interpolation and escapes included.
      final stringEnd = _stringLiteralEnd(source, i);
      if (stringEnd != null) {
        result.add(source.substring(i, stringEnd));
        i = stringEnd;
        continue;
      }

      if (code == 0x24 /* $ */ ) {
        var end = i + 1;
        while (end < source.length &&
            _isIdentifierPart(source.codeUnitAt(end))) {
          end++;
        }
        if (end > i + 1) {
          final name = source.substring(i + 1, end);
          // `<...>` type arguments may sit between the name and the call's
          // `(`; whitespace may not. They are captured so a retargeted call
          // emits `Ready<T>.fromTrusted()` instead of `Ready.fromTrusted<T>()`.
          var cursor = end;
          var typeArgs = '';
          if (cursor < source.length && source.codeUnitAt(cursor) == 0x3c) {
            final typeArgsStart = cursor;
            var depth = 0;
            while (cursor < source.length) {
              final c = source.codeUnitAt(cursor);
              if (c == 0x3c) depth++;
              if (c == 0x3e && --depth == 0) {
                cursor++;
                break;
              }
              cursor++;
            }
            typeArgs = source.substring(typeArgsStart, cursor);
          }
          final isCall =
              cursor < source.length && source.codeUnitAt(cursor) == 0x28;
          final fields = variantShapes[name];
          if (isCall && fields != null) {
            final close = _matchingParen(source, cursor);
            if (close != null) {
              // [close] is one past the closing paren, so the argument text
              // excludes it.
              final args = source.substring(cursor + 1, close - 1);
              // An object pattern (`case $Variant(message: final message)`)
              // is a TYPE match, not a construction — retargeting it to
              // `Variant.fromTrusted(...)` produces unanalyzable code (#291).
              if (!_isObjectPattern(args)) {
                result.add(_retargetVariantCall(name, typeArgs, args, fields));
                i = close;
                continue;
              }
            }
          }
          result.add(name);
          i = end;
          continue;
        }
      }

      result.add(source[i]);
      i++;
    }
    return result.join();
  }

  /// Index just past the `)` matching the `(` at [open], or `null` when the
  /// call is unterminated. Strings and comments are skipped so their parens
  /// never change the nesting depth.
  static int? _matchingParen(String s, int open) {
    var depth = 0;
    var i = open;
    while (i < s.length) {
      final stringEnd = _stringLiteralEnd(s, i);
      if (stringEnd != null) {
        i = stringEnd;
        continue;
      }
      if (s.codeUnitAt(i) == 0x2f /* / */ && i + 1 < s.length) {
        final next = s.codeUnitAt(i + 1);
        if (next == 0x2f) {
          i = _endOfLineComment(s, i + 2);
          continue;
        }
        if (next == 0x2a) {
          i = _endOfBlockComment(s, i + 2);
          continue;
        }
      }
      final c = s.codeUnitAt(i);
      if (c == 0x28 /* ( */ ) depth++;
      if (c == 0x29 /* ) */ && --depth == 0) return i + 1;
      i++;
    }
    return null;
  }

  /// Whether an argument list is an object PATTERN rather than a constructor
  /// invocation. Object patterns bind with `final`/`var` (or `_`) inside their
  /// fields; a real expression argument never contains those tokens. Keeping
  /// the check to this narrow, positive signal avoids rewriting ordinary calls
  /// while leaving the plain `$Variant` -> `Variant` type lowering intact.
  static bool _isObjectPattern(String args) =>
      RegExp(r'(^|[,{(\s])(final|var)\s').hasMatch(args);

  /// Builds a `Variant.fromTrusted(...)` call from a source `$Variant(...)`.
  /// Named arguments are kept verbatim; positional ones bind to the target
  /// field of the same position; required fields the source omitted are
  /// supplied from their own field-formal defaults (#291).
  static String _retargetVariantCall(
    String name,
    String typeArgs,
    String args,
    List<PolymorphicField> fields,
  ) {
    final pieces = _splitArgs(args);
    final forwarded = <String>[];
    final supplied = <String>{};
    var positionalIndex = 0;
    for (final piece in pieces) {
      final named = _namedArgTarget(piece);
      if (named != null) {
        forwarded.add(piece);
        supplied.add(named);
        continue;
      }
      final targetName = positionalIndex < fields.length
          ? fields[positionalIndex].name
          : piece.trim();
      if (positionalIndex < fields.length) positionalIndex++;
      forwarded.add('$targetName: ${piece.trim()}');
      supplied.add(targetName);
    }
    for (final field in fields) {
      if (field.isNullable ||
          field.constructorDefault == null ||
          supplied.contains(field.name)) {
        continue;
      }
      forwarded.add(
        '${field.name}: '
        '${_defaultOrReject(field.constructorDefault!, name, field.name, field.staticMemberNames)}',
      );
    }
    return '$name$typeArgs.fromTrusted(${forwarded.join(', ')})';
  }

  /// Splits an argument list at top-level commas. Nested `(`, `[` and `{`
  /// groups (and string literals/comments) are copied without splitting.
  static List<String> _splitArgs(String args) {
    final pieces = <String>[];
    var start = 0;
    var depth = 0;
    var i = 0;
    while (i < args.length) {
      final stringEnd = _stringLiteralEnd(args, i);
      if (stringEnd != null) {
        i = stringEnd;
        continue;
      }
      final c = args.codeUnitAt(i);
      if (c == 0x28 /* ( */ || c == 0x5b /* [ */ || c == 0x7b /* { */ ) {
        depth++;
      } else if (c == 0x29 /* ) */ || c == 0x5d /* ] */ || c == 0x7d /* } */ ) {
        depth--;
      } else if (c == 0x2c /* , */ && depth == 0) {
        pieces.add(args.substring(start, i));
        start = i + 1;
      }
      i++;
    }
    final tail = args.substring(start);
    if (tail.trim().isNotEmpty || pieces.isNotEmpty) pieces.add(tail);
    return pieces;
  }

  /// The field name of a named argument (`message: expr` -> `message`), or
  /// `null` for a positional expression. A ternary's `:` is not a named
  /// argument because the text before it is not a bare identifier.
  static String? _namedArgTarget(String piece) {
    final colon = piece.indexOf(':');
    if (colon < 1) return null;
    final lhs = piece.substring(0, colon).trim();
    if (lhs.isEmpty) return null;
    for (final unit in lhs.codeUnits) {
      if (!_isIdentifierPart(unit)) return null;
    }
    return lhs;
  }

  static int _endOfLineComment(String s, int i) {
    while (i < s.length && s.codeUnitAt(i) != 0x0a) {
      i++;
    }
    return i;
  }

  static int _endOfBlockComment(String s, int i) {
    while (i + 1 < s.length) {
      if (s.codeUnitAt(i) == 0x2a && s.codeUnitAt(i + 1) == 0x2f) return i + 2;
      i++;
    }
    return s.length;
  }

  /// Index just past the string literal beginning at [i], or `null` when [i]
  /// does not start one. Handles raw (`r`/`R`) prefixes, single/double quotes,
  /// triple quotes and backslash escapes. An unterminated literal is copied to
  /// the end verbatim — fail closed, never a half-rewritten body.
  static int? _stringLiteralEnd(String s, int i) {
    var start = i;
    var raw = false;
    final first = s.codeUnitAt(i);
    if ((first == 0x72 /* r */ || first == 0x52 /* R */ ) &&
        i + 1 < s.length &&
        (i == 0 || !_isIdentifierPart(s.codeUnitAt(i - 1)))) {
      final next = s.codeUnitAt(i + 1);
      if (next == 0x27 || next == 0x22) {
        raw = true;
        start = i + 1;
      }
    }
    final quote = s.codeUnitAt(start);
    if (quote != 0x27 && quote != 0x22) return null;
    if (!raw && start > 0 && _isIdentifierPart(s.codeUnitAt(start - 1))) {
      return null;
    }

    final triple =
        start + 2 < s.length &&
        s.codeUnitAt(start + 1) == quote &&
        s.codeUnitAt(start + 2) == quote;
    var j = start + (triple ? 3 : 1);
    while (j < s.length) {
      final c = s.codeUnitAt(j);
      if (!raw && c == 0x5c /* \ */ ) {
        j += 2;
        continue;
      }
      if (c == quote) {
        if (!triple) return j + 1;
        if (j + 2 < s.length &&
            s.codeUnitAt(j + 1) == quote &&
            s.codeUnitAt(j + 2) == quote) {
          return j + 3;
        }
      }
      j++;
    }
    return s.length;
  }

  static bool _isIdentifierPart(int code) =>
      (code >= 0x41 && code <= 0x5a) || // A-Z
      (code >= 0x61 && code <= 0x7a) || // a-z
      (code >= 0x30 && code <= 0x39) || // 0-9
      code == 0x5f || // _
      code == 0x24; // $

  static bool _isIdentifierStart(int code) =>
      (code >= 0x41 && code <= 0x5a) || // A-Z
      (code >= 0x61 && code <= 0x7a) || // a-z
      code == 0x5f || // _
      code == 0x24; // $

  /// Whether a forwarded leaf default [code] names something the union
  /// factory cannot resolve in its own scope — a reference to one of the
  /// leaf's own static members ([staticNames], e.g. `static const defaultP`,
  /// which the generated leaf does NOT re-declare) or a reference qualified
  /// with the leaf's own lowered name (`B.defaultP`). Literals (`'bp'`, `1`,
  /// `true`, `null`), library-level constants (`kDefault`, visible in the
  /// generated shared part), and references to OTHER library-scope types
  /// (`SomeEnum.value`) resolve unchanged and are allowed.
  static bool _referencesOwnStatic(
    String code,
    String selfLowered,
    Set<String> staticNames,
  ) {
    if (staticNames.isEmpty) return false;
    final text = _codeOnly(code);
    var i = 0;
    while (i < text.length) {
      if (!_isIdentifierStart(text.codeUnitAt(i))) {
        i++;
        continue;
      }
      final start = i;
      while (i < text.length && _isIdentifierPart(text.codeUnitAt(i))) {
        i++;
      }
      final token = text.substring(start, i);
      if (!staticNames.contains(token)) continue;
      // A qualified reference (`Other.token`) is another type's member; only
      // this class's own name makes it OURS. A bare token is always a
      // reference to the static. Scanning every token (not just a bare or
      // leading-qualified whole expression) is what catches a compound
      // default like `fallback + 1` (review finding on #1022).
      var j = start - 1;
      while (j >= 0 && _isSpace(text.codeUnitAt(j))) {
        j--;
      }
      if (j < 0 || text.codeUnitAt(j) != 0x2e /* . */ ) return true;
      var k = j - 1;
      while (k >= 0 && _isSpace(text.codeUnitAt(k))) {
        k--;
      }
      final qualifierEnd = k + 1;
      while (k >= 0 && _isIdentifierPart(text.codeUnitAt(k))) {
        k--;
      }
      if (text.substring(k + 1, qualifierEnd) == selfLowered) return true;
    }
    return false;
  }

  static bool _isSpace(int code) =>
      code == 0x20 || code == 0x09 || code == 0x0a || code == 0x0d;

  /// [source] with string-literal contents and comments blanked to spaces, so
  /// the identifier detectors see CODE only.
  ///
  /// `$Tier.` inside `r'$Tier.'` and a `fallback` inside a comment are prose;
  /// treating them as references dropped a valid default (or refused one that
  /// resolves). The offsets are preserved, so a token scan over the result
  /// indexes the original expression's identifiers exactly.
  static String _codeOnly(String source) {
    // Blanked in place in the code-unit buffer rather than appended to a
    // `StringBuffer`: this emitter's zero-`StringBuffer` gate is what keeps the
    // class body on `code_builder`, and a scanner is no exception to it.
    final units = source.codeUnits.toList();
    var i = 0;
    while (i < source.length) {
      int? blankEnd;
      if (source.codeUnitAt(i) == 0x2f /* / */ && i + 1 < source.length) {
        final next = source.codeUnitAt(i + 1);
        if (next == 0x2f) {
          blankEnd = _endOfLineComment(source, i + 2);
        } else if (next == 0x2a) {
          blankEnd = _endOfBlockComment(source, i + 2);
        }
      }
      blankEnd ??= _stringLiteralEnd(source, i);
      if (blankEnd == null) {
        i++;
        continue;
      }
      for (var j = i; j < blankEnd; j++) {
        units[j] = 0x20 /* space */;
      }
      i = blankEnd;
    }
    return String.fromCharCodes(units);
  }

  /// Returns [code] unchanged when the union factory can resolve it, or
  /// refuses generation with a diagnostic naming the field (#609). A leaf's
  /// static-member default is stored verbatim by the resolver
  /// (`hierarchy_resolver.dart` `defaultValueCode`) and would be emitted into
  /// the union factory, which does not declare that member — the generated
  /// library would not compile. A library-level constant the union factory
  /// can see is allowed through unchanged.
  static String _defaultOrReject(
    String code,
    String selfLowered,
    String fieldName,
    Set<String> staticNames,
  ) {
    if (_referencesOwnStatic(code, selfLowered, staticNames)) {
      throw ArgumentError.value(
        code,
        'constructor default for $fieldName',
        'the default `$code` names a static member of the leaf, which the '
            'generated union does not re-declare, so the forwarded default would '
            'not resolve in the union factory\'s scope. Use a literal default or '
            'a reference the union factory can see.',
      );
    }
    return code;
  }

  /// Names a skipped forwarded member in the build log (issue #271 §3.4).
  void _logSkipped(ZorphyNodeIr node, String name) {
    // ignore: avoid_print
    print(
      'zorphy: union ${node.cleanName} — skipped member "$name": the sealed '
      'root already declares a member with that name',
    );
  }

  void _logSkippedUnnamedFactory(ZorphyNodeIr node) {
    // ignore: avoid_print
    print(
      'zorphy: union ${node.cleanName} — skipped unnamed body factory: the '
      'sealed root already declares the generated unnamed const constructor',
    );
  }

  // ── Value methods ─────────────────────────────────────────────────

  List<Method> _valueMethods(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
    bool isEntity,
  ) {
    final methods = <Method>[
      _copyWithGetter(node, fields),
      _equals(node, fields),
      _hashCode(node, fields),
      _toString(node, fields),
    ];
    return methods;
  }

  /// The `<Super>CopyWith` type reference a leaf's `CopyWith` interface must
  /// `implements`, or `null` when the leaf has no superclass that exposes a
  /// `copyWith` getter.
  ///
  /// A superclass exposes a `copyWith` getter exactly when it is a concrete
  /// leaf in ITS OWN library — its subtypes live in other libraries, so it is
  /// emitted as a standalone `final class` with a `copyWith` getter there. The
  /// cross-library leaf's getter then overrides that getter, and the child
  /// interface must implement the parent's `CopyWith` interface (return-type
  /// covariance) or the library fails `invalid_override` (review finding on
  /// #436). A sealed superclass (subtypes in the same library) emits no getter,
  /// so its leaf needs no `implements` and the interface stays standalone.
  ///
  /// The reference binds the parent's type parameters with the CHILD's own
  /// (arities already match, #231): `CircleCopyWith implements
  /// IntermediateCopyWith`, `SliceDataCopyWith<T> implements
  /// AsyncSliceCopyWith<T>`.
  String? _copyWithSuperInterface(ZorphyNodeIr node) {
    final superTypes = node.superTypes;
    if (superTypes.isEmpty) return null;
    // Walk `superTypes` in order and select the nearest ancestor that is a
    // concrete leaf in ITS OWN library — that ancestor emits a `copyWith`
    // getter the leaf's getter overrides, so the leaf's `CopyWith` interface
    // must implement the ancestor's (review findings on #436/#437). A
    // same-library intermediate declares no getter of its own (it inherits the
    // nearest ancestor's), so skipping it and binding to the ancestor keeps
    // `CircleCopyWith` a subtype of `ShapeCopyWith` instead of an unrelated
    // interface that fails `invalid_override`. `isConcreteLeaf` is the GLOBAL
    // leaf-ness; a cross-library base is a leaf in its own library even though
    // a foreign subtype makes it non-leaf globally — so ask the library-LOCAL
    // question (`_isLocalLeaf`). When no ancestor qualifies the interface stays
    // standalone (`null`).
    ZorphyNodeIr? parent;
    for (final candidate in superTypes) {
      if (_isLocalLeaf(candidate)) {
        parent = candidate;
        break;
      }
    }
    if (parent == null) return null;
    // Bind the parent's type parameters with the CHILD's own (arities already
    // match, #231) — but only when the parent is generic. A non-generic parent
    // interface declares no type parameters, so passing type arguments to it
    // (`CircleCopyWith<T> implements ShapeCopyWith<T>` where `ShapeCopyWith`
    // is non-generic) does not compile; the `extends` clause already handles
    // this via `_superTypeName`, and the interface reference must use the same
    // rule (review finding on #437).
    final typeArgs = parent.typeParameters.isEmpty
        ? ''
        : typeArgumentList(node);
    return '${parent.cleanName}CopyWith$typeArgs';
  }

  /// Whether [node] is a concrete leaf WITHIN its own library — no subtype is
  /// declared in the same library. A cross-library base whose only subtypes are
  /// foreign is a local leaf (it emits its own `copyWith` getter); a base with
  /// a same-library subtype is a sealed intermediate (no getter).
  static bool _isLocalLeaf(ZorphyNodeIr node) {
    final prefix = _libraryPrefix(node);
    for (final child in node.directSubTypes) {
      if (_libraryPrefix(child) == prefix) return false;
    }
    return true;
  }

  /// The `libraryUri` part of a node's `qualifiedName` (`libraryUri#ClassName`).
  static String _libraryPrefix(ZorphyNodeIr node) {
    final separator = node.qualifiedName.indexOf('#');
    return separator == -1
        ? node.qualifiedName
        : node.qualifiedName.substring(0, separator);
  }

  /// The top-level specs pairing a leaf's public `<Class>CopyWith` interface
  /// with its private `_<Class>CopyWith` carrier (issue #432).
  ///
  /// The interface's `call` exposes strictly typed parameters (`T? staleData`),
  /// so `copyWith(staleData: 'wrong')` on a `Failed<int>` is a compile-time
  /// error. The carrier widens the same parameters to `Object? = _sentinel` —
  /// a valid contravariant override, since `T? <: Object?` for every `T` —
  /// which keeps the three-way sentinel semantics (omitted keeps, explicit
  /// `null` clears, value replaces) at runtime. Emitted once per leaf, beside
  /// the leaf's own class.
  List<Spec> copyWithCarrierSpecs(
    ZorphyNodeIr node,
    List<PolymorphicField> fields, {
    bool includeSuperInterface = true,
  }) {
    final interfaceName = '${node.cleanName}CopyWith';
    final carrierName = '_${node.cleanName}CopyWith';
    final typeParams = node.typeParameters;
    final typeArgs = typeArgumentList(node);
    final selfType = '${node.cleanName}$typeArgs';
    // A cross-library leaf's `copyWith` getter overrides the getter its
    // superclass generated in the superclass's OWN library, so the child
    // interface must implement that superclass's `CopyWith` interface — with
    // the child's type arguments binding the parent's parameters — or the
    // overriding getter's return type is unrelated and the library fails with
    // `invalid_override` (review finding on #436). A standalone interface (no
    // superclass, or a sealed superclass with no getter) is left unchanged.
    // `emitNode` emits a self-contained fragment with no `extends`, so it must
    // not name a superclass interface the fragment does not declare.
    final superInterface = includeSuperInterface
        ? _copyWithSuperInterface(node)
        : null;

    String paramType(PolymorphicField field) => field.isNullable
        ? _lowerType(field.emittedType)
        : '${_lowerType(field.type)}?';

    // A plain `dynamic` field admits null even though its source `?` is
    // absent (`isNullable == false`): the patch contract requires an explicit
    // `null` to CLEAR it, while an omitted argument keeps the current value.
    // The plain non-nullable `== null ? keep : …` form cannot tell the two
    // apart, so `dynamic` takes the nullable sentinel three-way form too
    // (#433 review). Every other non-nullable field keeps the keep-on-null
    // form unchanged.
    bool usesSentinel(PolymorphicField field) =>
        field.isNullable || PolymorphicClassEmitter.isDynamicField(field);

    return [
      Class((c) {
        c.name = interfaceName;
        c.abstract = true;
        c.modifier = ClassModifier.interface;
        if (superInterface != null) {
          c.implements.add(referType(superInterface));
        }
        for (final parameter in typeParams) {
          c.types.add(genericParameterSpec(parameter));
        }
        c.methods.add(
          Method((m) {
            m.name = 'call';
            m.returns = referType(selfType);
            for (final field in fields) {
              m.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  p.type = referType(paramType(field));
                }),
              );
            }
          }),
        );
      }),
      Class((c) {
        c.name = carrierName;
        c.modifier = ClassModifier.final$;
        for (final parameter in typeParams) {
          c.types.add(genericParameterSpec(parameter));
        }
        c.implements.add(referType('$interfaceName$typeArgs'));
        c.fields.add(
          Field((f) {
            f.name = '_value';
            f.modifier = FieldModifier.final$;
            f.type = referType(selfType);
          }),
        );
        c.constructors.add(
          Constructor((ctor) {
            ctor.constant = true;
            ctor.requiredParameters.add(
              Parameter((p) {
                p.name = '_value';
                p.toThis = true;
              }),
            );
          }),
        );
        c.methods.add(
          Method((m) {
            m.name = 'call';
            m.returns = referType(selfType);
            m.annotations.add(refer('override'));
            for (final field in fields) {
              m.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  // The carrier widens the interface's typed parameter to
                  // `Object?` — a valid contravariant override, since
                  // `T? <: Object?` for every `T`. A nullable field (or a
                  // plain `dynamic` field, which admits null) defaults to the
                  // sentinel so an explicit `null` still means "clear"; a
                  // non-nullable field takes a plain `Object?` (omitted or
                  // `null` both mean "keep", as `?? this.field` did).
                  p.type = referType('Object?');
                  if (usesSentinel(field)) p.defaultTo = Code(sentinel);
                }),
              );
            }
            final args = [
              for (final field in fields)
                if (usesSentinel(field))
                  '${field.name}: _zorphyCopyWithIdentical(${field.name}, $sentinel) '
                      '? _value.${field.name} : ${field.name} as ${_lowerType(field.emittedType)}'
                else
                  '${field.name}: ${field.name} == null '
                      '? _value.${field.name} : ${field.name} as ${_lowerType(field.type)}',
            ];
            // A zero-field leaf still reads `_value` here, so the carrier's
            // field is never `unused_field` in the generated library. The bare
            // `_value;` expression statement is that read — `_value` is a
            // FIELD, not a local, so no `unused_local_variable` ignore applies.
            final body = args.isEmpty
                ? 'return $selfType.fromTrusted();'
                : 'return $selfType.fromTrusted(${args.join(', ')});';
            m.body = Code('_value;\n$body');
          }),
        );
      }),
    ];
  }

  /// `<Class>CopyWith<T> get copyWith => _<Class>CopyWith<T>(this);`
  ///
  /// `copyWith` is a GETTER returning a callable, not a method (issue #432):
  /// the public `<Class>CopyWith` interface types every parameter strictly
  /// (`T? staleData`), so an invalid argument is a COMPILE-time error, while
  /// the private carrier's `call` widens the parameters to
  /// `Object? = _sentinel` — a valid contravariant override — keeping the
  /// sentinel's three-way semantics: omitted keeps the value, an explicit
  /// `null` CLEARS a nullable field, and a value replaces it. A method-shaped
  /// `copyWith({Object? staleData = _sentinel, ...})` with an `as T?` cast
  /// instead accepted any value at compile time and crashed at runtime.
  ///
  /// A generic class keeps its type arguments in both the return type and the
  /// `fromTrusted` call (`SliceLoadingCopyWith<T> get copyWith`): the bare
  /// name would re-instantiate them as `dynamic` and lose the receiver's
  /// argument.
  Method _copyWithGetter(ZorphyNodeIr node, List<PolymorphicField> fields) {
    final typeArgs = typeArgumentList(node);
    return Method((m) {
      m.type = MethodType.getter;
      m.name = 'copyWith';
      m.returns = referType('${node.cleanName}CopyWith$typeArgs');
      m.lambda = true;
      m.body = Code('_${node.cleanName}CopyWith$typeArgs(this)');
    });
  }

  /// `==` — identity short-circuit, a runtime-type guard so a sibling leaf
  /// never compares equal, then every declared field.
  Method _equals(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.name = '==';
      m.returns = referType('bool');
      m.annotations.add(refer('override'));
      m.requiredParameters.add(
        Parameter((p) {
          p.name = 'other';
          p.type = referType('Object');
        }),
      );
      final checks = [
        // The left reference is qualified with `this.`: a field literally named
        // `other` would otherwise resolve to the equality PARAMETER, making
        // `other == other.other` compare the parameter to itself.
        // A snapshotted collection is a DIFFERENT instance on every value, so
        // a plain `==` compares identities and breaks `value == value.copyWith()`;
        // those fields compare their contents instead (#285 review).
        for (final field in fields)
          _comparesByContent(node, field)
              ? 'ZorphyCollections.equals('
                    'this.${field.name}, other.${field.name})'
              : 'this.${field.name} == other.${field.name}',
      ];
      // `operator ==` is the method NAME (the repo's own convention in
      // `equals_tostring_generator.dart`); a bare `==` name emits
      // `bool ==(Object other)`, which is not Dart.
      m.name = 'operator ==';
      m.body = Code(
        checks.isEmpty
            ? 'if (identical(this, other)) return true;\n'
                  'return other is ${node.cleanName};'
            : 'if (identical(this, other)) return true;\n'
                  'return other is ${node.cleanName} && ${checks.join(' && ')};',
      );
    });
  }

  /// `hashCode` — every declared field, so equal instances hash equal.
  ///
  /// A fieldless (nullary) leaf has no field list to hash, so it defers to
  /// [_nullaryHashCode], whose rule is the one `==` uses: `==` is
  /// `other is <Leaf>` and therefore blind to the type argument. A leaf WITH
  /// fields hashes `Object.hashAll` over them.
  Method _hashCode(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.type = MethodType.getter;
      m.name = 'hashCode';
      m.returns = referType('int');
      m.annotations.add(refer('override'));
      m.lambda = true;
      m.body = Code(
        // `Object.hash` requires 2..20 positional arguments: a one-field leaf
        // (`Object.hash(x)`) and a >20-field leaf both fail to compile.
        // `Object.hashAll` accepts any nonempty iterable, covering both ends.
        fields.isEmpty
            ? _nullaryHashCode(node)
            : 'Object.hashAll([${[for (final f in fields) _comparesByContent(node, f) ? 'ZorphyCollections.hash(${f.name})' : f.name].join(', ')}])',
      );
    });
  }

  /// `hashCode` for a fieldless (nullary) leaf.
  ///
  /// A nullary leaf's `==` is `other is <Leaf>` (see [_equals]) — it ignores
  /// every type argument, so `AsyncSliceIdle<int>() == AsyncSliceIdle<String>()`.
  /// `runtimeType.hashCode` would include the type argument and disagree with
  /// `==` across element types, breaking the `a == b => a.hashCode ==
  /// b.hashCode` contract (#474). A generic leaf therefore hashes to a
  /// per-class constant that does not depend on `T` — the string literal's
  /// hash — matching the `==` that ignores `T`. A non-generic leaf's
  /// `runtimeType` already carries no type argument, so it stays as-is.
  String _nullaryHashCode(ZorphyNodeIr node) => node.typeParameters.isEmpty
      ? 'runtimeType.hashCode'
      : "'${node.cleanName}'.hashCode";

  /// `toString` — the class name and every field, in declaration order.
  Method _toString(ZorphyNodeIr node, List<PolymorphicField> fields) {
    return Method((m) {
      m.name = 'toString';
      m.returns = referType('String');
      m.annotations.add(refer('override'));
      // The label is emitted source (so a `$`-bearing name is escaped); the
      // value slot is a braced interpolation, which a `$`-bearing field needs
      // (`$$all` alone would parse as an escaped `$` plus `all`). A
      // `@ZorphyRedacted()` field keeps its label but gets a fixed marker
      // instead of the interpolation, so its value never reaches the string.
      final rendered = fields
          .map(
            (f) =>
                '${dartStringContents(f.name)}: '
                '${f.isRedacted ? redactedMarker : '\${${f.name}}'}',
          )
          .join(', ');
      m.lambda = true;
      m.body = Code(
        fields.isEmpty
            ? dartStringLiteral(node.cleanName)
            : "'${dartStringContents(node.cleanName)}($rendered)'",
      );
    });
  }

  /// Lowers `$`-prefixed class names the way every other generator does.
  static String _lowerType(String type) => type.replaceAll(r'$', '');

  /// Whether [field] is a plain `dynamic` field (no `?`, no type arguments).
  ///
  /// `dynamic` admits null at the type level even though the source `?` is
  /// absent, so `copyWith` must give it the sentinel three-way semantics — an
  /// explicit `null` clears, an omitted argument keeps (#433 review).
  static bool isDynamicField(PolymorphicField field) =>
      !field.isNullable && field.type.trim() == 'dynamic';

  /// The `extends`-clause spelling of [parent] as seen from [child]
  /// (issue #231): the bare name for a non-generic parent, the parent name
  /// bound with the CHILD's own type parameters for a generic one —
  /// `AsyncSlice<T>` under `class SliceData<T>`. [isEmittableChild] has
  /// already guaranteed the arities match.
  static String _superTypeName(ZorphyNodeIr parent, ZorphyNodeIr child) {
    if (parent.typeParameters.isEmpty) return parent.cleanName;
    return '${parent.cleanName}<${bareParameterNames(child.typeParameters).join(', ')}>';
  }

  /// The bare name of one type-parameter declaration:
  /// `'T extends num'` -> `'T'`.
  static String _bareName(String parameter) {
    final separator = parameter.indexOf(' extends ');
    return separator == -1
        ? parameter.trim()
        : parameter.substring(0, separator).trim();
  }

  /// The library-level `_sentinel` the emitted `copyWith` parameters default
  /// to, as the specs that declare it: a distinct private [sentinelType] class
  /// plus its canonical const [sentinel] instance.
  ///
  /// The sentinel must be a DECLARATION, not a bare identifier: `Object note =
  /// _sentinel` does not compile unless `_sentinel` exists, and a per-class
  /// private constant would be invisible to the leaf that needs it. And it must
  /// be an instance of a DEDICATED type, not a plain `Object()`: Dart
  /// canonicalizes const objects, so a `const Object()` a caller passes would be
  /// `identical` to the sentinel and the method would read an explicit value as
  /// omission. A private class no caller can construct keeps `identical(...)`
  /// meaning exactly "the argument was omitted".
  ///
  /// ONE declaration per library: a caller combining several [emitNode]
  /// fragments into one library emits these specs once, not per fragment.
  List<Spec> _sentinelDeclarations() {
    return [
      Class((c) {
        c.name = sentinelType;
        c.modifier = ClassModifier.final$;
        c.constructors.add(
          Constructor((ctor) {
            ctor.constant = true;
          }),
        );
      }),
      Field((f) {
        f.name = sentinel;
        f.modifier = FieldModifier.constant;
        f.type = referType('Object');
        f.assignment = Code('$sentinelType()');
      }),
      // The carrier's identity test must not be shadowed by a carrier
      // parameter that happens to be named `identical` (a `dynamic`/nullable
      // field of that name emits `Object? identical`, which would make a bare
      // `identical(...)` call resolve to the parameter and fail to compile —
      // review finding on #435). Route the test through this library-private
      // top-level helper, whose name no field parameter can shadow.
      Method((m) {
        m
          ..name = '_zorphyCopyWithIdentical'
          ..returns = refer('bool')
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'a'
                ..type = refer('Object?'),
            ),
          )
          ..requiredParameters.add(
            Parameter(
              (p) => p
                ..name = 'b'
                ..type = refer('Object?'),
            ),
          )
          ..body = const Code('return identical(a, b);');
      }),
    ];
  }
}
