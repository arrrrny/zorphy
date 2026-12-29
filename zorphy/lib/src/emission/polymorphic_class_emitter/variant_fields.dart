/// Variant field lookup and inherited-field plumbing.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

extension _PolymorphicVariantFields on PolymorphicClassEmitter {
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
          // The default is spliced into the ROOT factory, where a
          // `$`-prefixed type name does not exist: `const <$SlotBinding>[]`
          // must read `const <SlotBinding>[]` (issue #1275). The rewrite is
          // token-aware, so a `$` inside a string literal survives.
          spec.defaultTo = Code(_rewriteVariants(p.defaultValue!));
        } else if (inferred != null) {
          spec.defaultTo = Code(_rewriteVariants(inferred));
        }
      });
      (p.isOptionalPositional || p.isNamed ? optional : required).add(
        parameter,
      );
    }
    return (required, optional);
  }

  /// The variant leaf [factory] targets at or below [node], or `null` when the
  /// IR does not carry it (a cross-library target the resolver pruned) — the
  /// factory is then emitted with no parameters, which is still a legal
  /// redirect to a no-arg `fromTrusted`.
  ///
  /// The target's qualified identity is matched first so a same-named variant
  /// from another library is never selected; the bare className is the
  /// fallback only for hand-built IR without a qualified identity
  /// (arrrrny/zorphy#1447).
  ZorphyNodeIr? _variantNode(
    ZorphyNodeIr node,
    ZorphyVariantFactoryIr factory,
  ) {
    final qualified = factory.variantQualifiedName;
    ZorphyNodeIr? find(ZorphyNodeIr current) {
      final matches = qualified.isNotEmpty && current.qualifiedName.isNotEmpty
          ? current.qualifiedName == qualified
          : current.className == factory.variantClassName;
      if (matches) return current;
      for (final child in current.directSubTypes) {
        final hit = find(child);
        if (hit != null) return hit;
      }
      return null;
    }

    // `allConcreteLeaves` is itself derived from `directSubTypes`, so one
    // recursive walk visits every candidate exactly once (review nit #281).
    return find(node);
  }

  /// The variant leaf named [variantIdentity] at or below [node].
  ///
  /// [variantIdentity] is the qualified name (`libraryUri#ClassName`) the
  /// resolver records, or a legacy bare clean name for hand-built IR
  /// (arrrrny/zorphy#1447).
  ZorphyNodeIr? _findVariantNode(ZorphyNodeIr node, String variantIdentity) {
    final qualified = variantIdentity.contains('#');
    ZorphyNodeIr? find(ZorphyNodeIr current) {
      final matches = qualified
          ? current.qualifiedName == variantIdentity
          : current.cleanName == variantIdentity;
      if (matches) return current;
      for (final child in current.directSubTypes) {
        final hit = find(child);
        if (hit != null) return hit;
      }
      return null;
    }

    return find(node);
  }

  /// The `$Variant` token name the forwarded-body rewriter keys [variantShapes]
  /// by: the variant's clean class name, derived from the resolved node or —
  /// when the variant is absent from the hierarchy — the final `#`-separated
  /// segment of [variantIdentity].
  String _variantTokenName(ZorphyNodeIr node, String variantIdentity) {
    final variant = _findVariantNode(node, variantIdentity);
    if (variant != null) return variant.cleanName;
    final hash = variantIdentity.lastIndexOf('#');
    final tail = hash < 0
        ? variantIdentity
        : variantIdentity.substring(hash + 1);
    return concreteTypeName(tail);
  }

  /// Whether [a] and [b] belong to the same declaring library (their qualified
  /// names share the `libraryUri` prefix). `false` when either identity is not
  /// qualified.
  bool _sameLibrary(ZorphyNodeIr a, ZorphyNodeIr b) {
    final ai = a.qualifiedName.lastIndexOf('#');
    final bi = b.qualifiedName.lastIndexOf('#');
    if (ai <= 0 || bi <= 0) return false;
    return a.qualifiedName.substring(0, ai) == b.qualifiedName.substring(0, bi);
  }

  /// The fields a variant's generated `fromTrusted` accepts, in declaration
  /// order with inherited fields included — the shape a `$Variant(...)` call
  /// in a forwarded body is retargeted to (#291).
  List<PolymorphicField> _variantFieldsFor(
    ZorphyNodeIr node,
    String variantIdentity,
    Map<String, List<PolymorphicField>> fields,
  ) {
    final variant = _findVariantNode(node, variantIdentity);
    if (variant != null) {
      return _withInheritedFields(
        variant,
        fields[nodeMapKey(variant)] ?? fields[variant.className] ?? const [],
        fields,
      );
    }
    // A cross-library variant may be absent from this hierarchy's walk; fall
    // back to the fields map keyed by its qualified identity, or by its
    // declared (prefixed) name for legacy hand-built IR (#1447).
    final hash = variantIdentity.lastIndexOf('#');
    final qualified = hash >= 0;
    final cleanTail = concreteTypeName(
      qualified ? variantIdentity.substring(hash + 1) : variantIdentity,
    );
    if (qualified) {
      final wanted = variantIdentity.replaceAll(r'$', '');
      var sameNamedQualifiedExists = false;
      for (final entry in fields.entries) {
        final key = entry.key;
        if (key.contains('#')) {
          if (key.replaceAll(r'$', '') == wanted) return entry.value;
          if (concreteTypeName(key.substring(key.lastIndexOf('#') + 1)) ==
              cleanTail) {
            sameNamedQualifiedExists = true;
          }
        }
      }
      // Only a single-library map that carries no qualified same-named key may
      // fall back to the legacy bare key; never pick another library's entry.
      if (sameNamedQualifiedExists) return const <PolymorphicField>[];
      for (final entry in fields.entries) {
        if (!entry.key.contains('#') &&
            concreteTypeName(entry.key) == cleanTail) {
          return entry.value;
        }
      }
      return const <PolymorphicField>[];
    }
    final qualifiedMatches = <List<PolymorphicField>>[];
    for (final entry in fields.entries) {
      final key = entry.key;
      if (key.contains('#')) {
        if (concreteTypeName(key.substring(key.lastIndexOf('#') + 1)) ==
            cleanTail) {
          qualifiedMatches.add(entry.value);
        }
      } else if (concreteTypeName(key) == cleanTail) {
        return entry.value;
      }
    }
    // Resolve a unique qualified key for a legacy bare entry; more than one
    // library declaring the same variant name is ambiguous, so fail closed.
    if (qualifiedMatches.length == 1) return qualifiedMatches.single;
    return const <PolymorphicField>[];
  }
}
