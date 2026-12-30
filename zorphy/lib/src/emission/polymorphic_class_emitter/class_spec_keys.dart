/// Key and archetype-base members of the class spec.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// The `principalKey` getter's body for [keyFields].
///
/// One component reads itself; several compose the ordered COMPONENT MAP
/// (`<String, Object?>{'sellerId': sellerId, 'sku': sku}`) — the shape
/// `ZorphyEntityDescriptor.encodeKey` and `zfaEncodePrincipalKey` produce and
/// the only form `ZfaStore.read`/`delete`/`patch`/`compareAndSet` accept
/// (issue #1392). A Dart record cannot be a store key: its fields cannot be
/// enumerated without `dart:mirrors`, so the store rejects it with
/// `key.unsupported`. The record `typedef <Root>Key` and the `<Root>KeyField`
/// predicates stay for the typed-predicate path; the getter itself is the map.
///
/// The map literal is NOT `const`: its values are instance getters, so a
/// `const` literal is a compile error (`non_constant_map_value`) — caught by
/// the AOT probe, not by a text assertion.
String _principalKeyBody(List<String> keyFields) {
  if (keyFields.length == 1) return keyFields.single;
  // A composite identity is the component map in declaration order (issue
  // #1392). The explicit type argument keeps the literal assignable to the
  // getter's `Map<String, Object?>` return regardless of component
  // nullability; the literal is not `const` (its values are instance getters).
  return '<String, Object?>{${keyFields.map((key) => "${dartStringLiteral(key)}: $key").join(', ')}}';
}

/// The generated key-type name of [node]'s hierarchy: the ROOT's
/// `<Root>Key` typedef, declared once and shared by every subtype.
String _keyTypeName(ZorphyNodeIr node) => '${(node.root ?? node).cleanName}Key';

extension _PolymorphicClassSpecKeys on PolymorphicClassEmitter {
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
    final leafParameters = PolymorphicClassEmitter.bareParameterNames(
      node.typeParameters,
    );
    // Ancestors farthest-first, so a nearer declaration overwrites a farther
    // one and the leaf's own list overwrites everything above it.
    for (final ancestor in node.superTypes.reversed) {
      final ancestorParameters = PolymorphicClassEmitter.bareParameterNames(
        ancestor.typeParameters,
      );
      for (final field
          in fields[nodeMapKey(ancestor)] ??
              fields[ancestor.className] ??
              const <PolymorphicField>[]) {
        // A member this leaf (or an ancestor between it and the declaration)
        // computes as a getter is not stored here (issue #972): the generated
        // getter satisfies the ancestor's abstract declaration instead.
        if (node.isComputedMember(field.name)) continue;
        byName[field.name] = PolymorphicClassEmitter.substituteFieldScope(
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
          in fields[nodeMapKey(owner)] ??
              fields[owner.className] ??
              const <PolymorphicField>[]) {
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
}
