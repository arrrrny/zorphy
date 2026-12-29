/// Class spec assembly for one node.
///
/// Part of `polymorphic_class_emitter.dart`; see the facade for the emitter.
part of '../polymorphic_class_emitter.dart';

/// The library a qualified name (`libraryUri#ClassName`) belongs to (#1383).
String _libraryOfQualifiedName(String qualifiedName) {
  final sep = qualifiedName.indexOf('#');
  return sep < 0 ? qualifiedName : qualifiedName.substring(0, sep);
}

/// Whether [node] has any subtype (intermediate or leaf, directly or
/// transitively) declared outside its own library (#1383).
///
/// A sealed class cannot be extended or implemented outside its library, so a
/// node with a cross-library subtype must be emitted `base` (extendable across
/// the boundary) instead of `sealed`; the same applies to every ancestor with
/// such a descendant, which this per-node check sees because each node walks
/// its own subtree.
bool _hasCrossLibrarySubtype(ZorphyNodeIr node) {
  final ownLibrary = _libraryOfQualifiedName(node.qualifiedName);
  final seen = <ZorphyNodeIr>{node};
  final queue = <ZorphyNodeIr>[...node.directSubTypes];
  while (queue.isNotEmpty) {
    final subtype = queue.removeLast();
    if (_libraryOfQualifiedName(subtype.qualifiedName) != ownLibrary) {
      return true;
    }
    if (seen.add(subtype)) queue.addAll(subtype.directSubTypes);
  }
  return false;
}

extension _PolymorphicClassSpecStage on PolymorphicClassEmitter {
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
    // #1399: a non-leaf base extended from another library declares an
    // ABSTRACT `XCopyWith get copyWith` (the contract its cross-library
    // children implement and the descriptor/lenses call on the base type).
    bool abstractCopyWith = false,
    // #1399: a leaf whose parent is such a base overrides the parent's
    // abstract getter, so its concrete getter carries `@override`.
    bool copyWithOverride = false,
  }) {
    final ownFields =
        fields[nodeMapKey(node)] ??
        fields[node.className] ??
        const <PolymorphicField>[];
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
        c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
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
        // emitted class has a `toWire` from its codec, so the opt-in is
        // always satisfiable.
        c.implements.add(referType(wireCapability));
      } else {
        // #1383/#1399: a non-leaf with a cross-library descendant is emitted
        // `base` (extendable across the library boundary — a sealed/final class
        // cannot be extended outside its library); otherwise `sealed`. A
        // non-leaf declares abstract getters for its fields, so it is `abstract`.
        // An intermediate extends its nearest ancestor; only the ROOT has none.
        c.abstract = true;
        if (_hasCrossLibrarySubtype(node)) {
          c.modifier = ClassModifier.base;
        } else {
          c.sealed = true;
        }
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
              in fields[nodeMapKey(ancestor)] ??
                  fields[ancestor.className] ??
                  const <PolymorphicField>[])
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
        c.methods.addAll(
          _valueMethods(
            node,
            resolvedAllFields,
            isEntity,
            copyWithOverride: copyWithOverride,
          ),
        );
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

      // #1399: a cross-library abstract base declares the `copyWith` contract
      // as an ABSTRACT getter (no body — the base cannot construct itself).
      // The cross-library child's `XCopyWith` interface implements this
      // interface and the descriptor/lenses call `copyWith` on the base type,
      // resolving to the child's implementation at runtime.
      if (abstractCopyWith) {
        final getter = Method((m) {
          m.type = MethodType.getter;
          m.name = 'copyWith';
          m.returns = referType('${node.cleanName}CopyWith');
          // `@override` when the parent is itself a cross-library base (it
          // declares the same getter); a root base has no parent getter.
          if (ancestors.isNotEmpty && _isCrosslibBase(ancestors.first)) {
            m.annotations.add(refer('override'));
          }
        });
        c.methods.add(getter);
      }

      // A getter the source COMPUTED (a body, not a stored field) is emitted
      // verbatim (issue #972) — EXCEPT that a body carrying a `$Variant`
      // reference is token-aware variant-lowered like every other spliced
      // fragment (issue #1506): the generated class is `Child`, never
      // `$Child`, so an unlowered getter body would not compile. Lowering is
      // restricted to archetype names in scope, so unrelated `$` local
      // bindings and prose survive; the rewriter also skips strings/comments.
      final archetypeNames = node.computedGetters.isEmpty
          ? const <String>{}
          : _archetypeNamesInScope(node, fields.keys);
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
            m.body = Code(
              _rewriteVariants(
                getter.bodySource,
                archetypeNames: archetypeNames,
              ),
            );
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
            // A composite key getter yields the ordered component MAP the
            // store addresses rows by (issue #1392); a scalar keeps its own
            // component type. The CLASS BASE stays parameterized with the
            // typed record typedef (see _archetypeBase / _principalKeyType) —
            // the marker is pure and the record `KeyField` predicates are the
            // typed path — while the getter itself is the map, so
            // `store.read(descriptor, entity.principalKey)` type-checks and
            // round-trips.
            m.returns = referType(
              node.principalKeyFields.length > 1
                  ? 'Map<String, Object?>'
                  : _principalKeyType(node, fields),
            );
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

      // The spec's own NAMED constructors, mirrored last so the collision
      // check sees every member above (issue #1169).
      if (node.isConcreteLeaf) {
        c.constructors.addAll(_namedConstructors(node, resolvedAllFields, c));
      }
    });
  }
}

/// The clean names of every archetype a computed getter body may reference:
/// the node itself, its supertypes/subtypes/leaves, its hierarchy root's
/// whole tree, and every node emitted beside it in the same part.
Set<String> _archetypeNamesInScope(
  ZorphyNodeIr node,
  Iterable<String> fieldKeys,
) {
  final names = <String>{};
  void addNode(ZorphyNodeIr n) {
    names.add(n.cleanName);
    for (final superType in n.superTypes) {
      names.add(superType.cleanName);
    }
    for (final child in n.directSubTypes) {
      names.add(child.cleanName);
    }
    for (final leaf in n.allConcreteLeaves) {
      names.add(leaf.cleanName);
    }
  }

  addNode(node);
  final root = node.root;
  if (root != null) {
    final seen = <ZorphyNodeIr>{};
    void walk(ZorphyNodeIr n) {
      if (!seen.add(n)) return;
      addNode(n);
      for (final child in n.directSubTypes) {
        walk(child);
      }
    }

    walk(root);
  }
  for (final key in fieldKeys) {
    names.add(key.startsWith(r'$') ? key.substring(1) : key);
  }
  return names;
}
