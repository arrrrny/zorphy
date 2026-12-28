/// Value members: copyWith carriers, logging and the value method set.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// Whether [node] is a concrete leaf WITHIN its own library — no subtype is
/// declared in the same library. A cross-library base whose only subtypes are
/// foreign is a local leaf (it emits its own `copyWith` getter); a base with
/// a same-library subtype is a sealed intermediate (no getter).
bool _isLocalLeaf(ZorphyNodeIr node) {
  final prefix = _libraryPrefix(node);
  for (final child in node.directSubTypes) {
    if (_libraryPrefix(child) == prefix) return false;
  }
  return true;
}

/// Whether [node] is a NON-LEAF base that is extended from ANOTHER library:
/// it has at least one subtype declared in a different library. Such a base
/// must be emitted `base` (not `sealed`/`final`) and gets an abstract
/// `copyWith` getter + its `XCopyWith` interface — but NO concrete carrier
/// impl, because the impl would call the base's non-existent `fromTrusted`
/// (an abstract type cannot be constructed). #1399.
bool _isCrosslibBase(ZorphyNodeIr node) {
  if (node.isConcreteLeaf) return false;
  return node.directSubTypes.any(
    (child) => _libraryPrefix(child) != _libraryPrefix(node),
  );
}

/// The `libraryUri` part of a node's `qualifiedName` (`libraryUri#ClassName`).
String _libraryPrefix(ZorphyNodeIr node) {
  final separator = node.qualifiedName.indexOf('#');
  return separator == -1
      ? node.qualifiedName
      : node.qualifiedName.substring(0, separator);
}

extension PolymorphicClassValueMembers on PolymorphicClassEmitter {
  /// Names a skipped forwarded member in the build log (issue #271 §3.4).
  void _logSkipped(ZorphyNodeIr node, String name) {
    _log.warning(
      'zorphy: union ${node.cleanName} — skipped member "$name": the sealed '
      'root already declares a member with that name',
    );
  }

  void _logSkippedUnnamedFactory(ZorphyNodeIr node) {
    _log.warning(
      'zorphy: union ${node.cleanName} — skipped unnamed body factory: the '
      'sealed root already declares the generated unnamed const constructor',
    );
  }

  // ── Value methods ─────────────────────────────────────────────────

  List<Method> _valueMethods(
    ZorphyNodeIr node,
    List<PolymorphicField> fields,
    bool isEntity, {
    bool copyWithOverride = false,
  }) {
    final methods = <Method>[
      _copyWithGetter(node, fields, copyWithOverride: copyWithOverride),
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
  /// (arities already match, #231): `CircleCopyWith implements`
  /// `IntermediateCopyWith`, `SliceDataCopyWith<T> implements`
  /// `AsyncSliceCopyWith<T>`.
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
        : PolymorphicClassEmitter.typeArgumentList(node);
    return '${parent.cleanName}CopyWith$typeArgs';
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
    // A non-leaf base gets its `XCopyWith` interface but NO carrier impl: the
    // impl would call the base's non-existent `fromTrusted` (an abstract type
    // cannot be constructed). The abstract getter on the class is the contract
    // the cross-library child's interface implements and the descriptor/lenses
    // call on the base type. #1399.
    bool includeCarrierImpl = true,
    // The hierarchy's OWN-field map (className -> its declared PolymorphicField
    // list), needed to tell whether an ANCESTOR widened a field the child
    // redeclared non-nullable (review finding on #1388). Null for a single-node
    // fragment with no ancestors (emitNode).
    Map<String, List<PolymorphicField>>? ownFieldsByClass,
  }) {
    final interfaceName = '${node.cleanName}CopyWith';
    final carrierName = '_${node.cleanName}CopyWith';
    final typeParams = node.typeParameters;
    final typeArgs = PolymorphicClassEmitter.typeArgumentList(node);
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

    /// Whether [field]'s type references ANY of [node]'s generic type
    /// parameters — bare (`T? staleData`), a bounded declaration (`T extends
    /// num`, compared by bare name), or inside a compound type (`List<T>?`,
    /// `Map<String, T>?`).
    ///
    /// Such a field keeps the strict interface parameter (issue #432
    /// compile-time rejection); widening it to `Object?` would reintroduce the
    /// runtime-cast hole #432 fixed and break its compile-time negative test
    /// (review findings on #1388). Concrete nullable/dynamic fields are widened
    /// instead (issue #1387). The comparison is textual and word-boundary
    /// based, matching the facade's conservative textual style; it errs toward
    /// strict, which is the safe direction for #432.
    bool isTypeParameterField(ZorphyNodeIr node, PolymorphicField field) {
      final parameters = PolymorphicClassEmitter.bareParameterNames(
        node.typeParameters,
      );
      if (parameters.isEmpty) return false;
      final alternation = parameters.map(RegExp.escape).join('|');
      final reference = RegExp(r'\b(?:' + alternation + r')\b');
      return reference.hasMatch(field.type);
    }

    /// Whether an ANCESTOR declares [field]'s name with a sentinel-widened
    /// parameter (issue #1387 widening: nullable/dynamic, not a type-param
    /// field), so the child interface must stay at least `Object?` for that
    /// inherited name to remain a valid contravariant override of the parent
    /// interface (review finding on #1388). The ancestor's OWN scope decides
    /// its interface parameter.
    bool widenedByAncestor(
      ZorphyNodeIr node,
      PolymorphicField field,
      Map<String, List<PolymorphicField>>? ownFieldsByClass,
    ) {
      if (ownFieldsByClass == null) return false;
      for (final ancestor in node.superTypes) {
        for (final ancestorField
            in ownFieldsByClass[ancestor.className] ??
                const <PolymorphicField>[]) {
          if (ancestorField.name != field.name) continue;
          if (usesSentinel(ancestorField) &&
              !isTypeParameterField(ancestor, ancestorField)) {
            return true;
          }
        }
      }
      return false;
    }

    final specs = <Spec>[
      Class((c) {
        c.name = interfaceName;
        c.abstract = true;
        c.modifier = ClassModifier.interface;
        if (superInterface != null) {
          c.implements.add(referType(superInterface));
        }
        for (final parameter in typeParams) {
          c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
        }
        c.methods.add(
          Method((m) {
            m.name = 'call';
            m.returns = referType(selfType);
            for (final field in fields) {
              // Issue #1387: a concrete nullable/dynamic field's interface
              // parameter must not imply the `null` default — the carrier
              // defaults it to `_sentinel`, so an explicit `null` clears the
              // field, and the analyzer must not flag `copyWith(field: null)`
              // as redundant. Emitting `Object? = _sentinel` (a valid
              // contravariant override of the carrier's own signature) removes
              // the implicit null default. A generic type-parameter field
              // (`T? staleData`, including bounded/compound) keeps the strict
              // parameter (issue #432, review findings on #1388).
              final widenToSentinel =
                  usesSentinel(field) && !isTypeParameterField(node, field);
              // #1388 follow-on: a cross-library child (one whose interface implements a
              // parent interface) that redeclares a widened parent field
              // non-nullable must still emit that inherited parameter as
              // `Object?` (NO default, matching the child carrier's keep-on-null
              // form) to stay a valid contravariant override of the parent
              // interface, which widened it to `Object? = _sentinel`. The
              // narrower child type would be an invalid_override. Scoped to
              // nodes that implement a parent interface — same-library sealed
              // children stay unchanged (review finding on #1388).
              final forcedObject =
                  superInterface != null &&
                  !widenToSentinel &&
                  !isTypeParameterField(node, field) &&
                  widenedByAncestor(node, field, ownFieldsByClass);
              m.optionalParameters.add(
                Parameter((p) {
                  p.name = field.name;
                  p.named = true;
                  p.type = referType(
                    (widenToSentinel || forcedObject)
                        ? 'Object?'
                        : paramType(field),
                  );
                  if (widenToSentinel) p.defaultTo = Code(sentinel);
                }),
              );
            }
          }),
        );
      }),
    ];
    if (includeCarrierImpl) {
      specs.add(
        Class((c) {
          c.name = carrierName;
          c.modifier = ClassModifier.final$;
          for (final parameter in typeParams) {
            c.types.add(
              PolymorphicClassEmitter.genericParameterSpec(parameter),
            );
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
              // The `== null` check promotes the parameter to non-null, so the
              // cast goes through `promotedCast` (issue #1160) — unlike a site
              // where the value is not promoted, such as the field-detail
              // setter, which still casts.
              final args = [
                for (final field in fields)
                  if (usesSentinel(field))
                    '${field.name}: _zorphyCopyWithIdentical(${field.name}, $sentinel) '
                        '? _value.${field.name} : ${helpers.narrowingCast(field.name, _lowerType(field.emittedType))}'
                  else
                    '${field.name}: ${field.name} == null '
                        '? _value.${field.name} : ${helpers.promotedCast(field.name, _lowerType(field.type))}',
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
      );
    }
    return specs;
  }
}
