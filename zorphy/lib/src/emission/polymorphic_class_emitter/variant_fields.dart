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
        fields[nodeMapKey(variant)] ?? fields[variant.className] ?? const [],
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
}
