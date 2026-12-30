part of '../intent_emitter.dart';

extension _IntentClassSpec on IntentEmitter {
  /// One generated intent class: concrete for a leaf, abstract otherwise.
  ///
  /// Instantiable-ness comes from the SUBTREE, not from the declaration's
  /// `abstract` keyword: zorphy's `$`-prefix convention means `abstract class
  /// $InspectProductIntent` is the hand-written DECLARATION, and the generated
  /// class it names (`InspectProductIntent`) is concrete unless something
  /// further implements it. A node with subtypes is therefore abstract — and a
  /// sealed root is `sealed`, so `switch (intent)` over it is exhaustive.
  Class _classSpec(ZorphyNodeIr node) {
    final payload = _payloadFields(node);
    // #1399: a non-leaf intent base extended from another library is emitted
    // `base` (a sealed/final type cannot be implemented outside its library)
    // and declares the abstract `XCopyWith get copyWith` contract its
    // cross-library child's `CopyWith` interface implements.
    final crosslibBase = _isCrosslibBase(node);
    final parents = <Reference>[
      refer('ZorphyIntentBase'),
      // The wire capability is an opt-in interface, never a member of the
      // marker: a member on ZorphyIntentBase breaks every part generated
      // before it (#1041). Every intent class emits a bounded `toWire`, so
      // the opt-in is always satisfiable.
      refer('ZorphyBoundedWireEncodable'),
      // Same rule for the digest (#1059): every intent class emits
      // `intentDigest()`, so the capability is always satisfiable, and the
      // marker stays memberless for pre-3.7.0 parts.
      refer('ZorphyIntentDigestible'),
      for (final superType in node.superTypes) refer(superType.cleanName),
    ];
    // #864: the hand-written declaration's own `implements` clause is part of
    // the intent's contract, and `superTypes` is the archetype HIERARCHY, so a
    // plain interface (`abstract class $X implements KernelContract`) was
    // silently dropped. The resolver carries those clauses on
    // [ZorphyNodeIr.declaredInterfaces]; a name the hierarchy already emits
    // (the archetype base, or a parent lowered to its clean name) is skipped so
    // the class never declares the same interface twice.
    // Both producers already answer one normalised spelling: a hierarchy parent
    // is a clean name (`ProductIntent`) and a declared interface is
    // `NamedType.toSource()`, which drops the interstitial whitespace. So the
    // emitted text is its own dedupe key and no whitespace folding is needed.
    final taken = <String>{for (final parent in parents) parent.symbol ?? ''};
    for (final declared in node.declaredInterfaces) {
      if (taken.add(declared)) parents.add(refer(declared));
    }

    // A member redeclared from an ancestor overrides that ancestor's
    // declaration; one the node introduces does not, and marking it
    // `@override` is an analyzer error. An intent class `implements` its
    // generated ancestors, so an ancestor's stored field and its computed
    // getter both count (issue #972).
    final inheritedNames = <String>{
      for (final ancestor in node.superTypes)
        for (final field in ancestor.fields) field.name,
      for (final ancestor in node.superTypes)
        for (final getter in ancestor.computedGetters) getter.name,
    };

    return Class((c) {
      c.name = node.cleanName;
      // The node's declared type parameters (bounds included) reach the
      // generated class, so an interface that names one (`Holder<T>`) resolves
      // and the boundary codec's `CleanName<T>` signatures stay valid (#864).
      for (final parameter in node.typeParameters) {
        c.types.add(PolymorphicClassEmitter.genericParameterSpec(parameter));
      }
      c.implements.addAll(parents);
      if (node.isConcreteLeaf) {
        // A concrete intent is a value like any other archetype leaf
        // (`polymorphic_class_emitter/class_spec_stage.dart` marks them
        // `final`). Its emitted `==`/`hashCode` pair assumes no subclass can
        // exist: a subclass would compare equal to its parent through
        // `other is <Leaf>` while hashing its own `runtimeType`, breaking
        // `a == b ⇒ a.hashCode == b.hashCode`.
        c.modifier = ClassModifier.final$;
      } else if (crosslibBase) {
        c.modifier = ClassModifier.base;
        c.abstract = true;
      } else if (node.isSealedRoot) {
        c.sealed = true;
      } else {
        c.abstract = true;
      }

      for (final field in payload) {
        c.fields.add(
          Field((f) {
            f
              ..name = field.name
              ..modifier = FieldModifier.final$
              ..type = refer(_dartType(field));
          }),
        );
      }

      final descriptorFieldName = _descriptorFieldName(node);
      final descriptorGenerics = _subtreeTypeParameters(node);
      if (descriptorFieldName != null) {
        final typeArguments = _registryTypeArguments(descriptorGenerics);
        // A static field cannot name the class's type parameters, but it must
        // not erase them either (zorphy#998): its type is the intent
        // parameterized at each own parameter's bound, exactly the instantiation
        // the descriptor field below assigns.
        final ownTypeArguments = _registryTypeArguments(node.typeParameters);
        final fieldType = ownTypeArguments.isEmpty
            ? 'ZorphyIntentDescriptor<${node.cleanName}>'
            : 'ZorphyIntentDescriptor<${node.cleanName}<$ownTypeArguments>>';
        c.fields.add(
          Field((f) {
            f
              ..name = descriptorFieldName
              ..static = true
              ..modifier = FieldModifier.constant
              ..type = refer(fieldType)
              ..assignment = Code(
                typeArguments.isEmpty
                    ? '_${node.cleanName}Descriptor._()'
                    : '_${node.cleanName}Descriptor<$typeArguments>._('
                          'const <Type, Object? Function(Object?)>{})',
              );
          }),
        );
        // A generic leaf binds its decoders once here (zorphy#998): the
        // returned descriptor carries the map, so `fromWire` can decode the
        // type parameters without the caller repeating them.
        if (descriptorGenerics.isNotEmpty) {
          c.methods.add(_descriptorFactory(node, descriptorGenerics));
        }
      }

      c.constructors.add(_constructor(payload));

      c.methods.addAll([
        _fromWireMethod(node, payload),
        _intentNameGetter(node),
        _replaySafeGetter(node),
        _toWireMethod(node, payload),
        _intentDigestMethod(node, payload),
        // A concrete intent is a value like any other (issue #1137): it gets
        // the same equality, typed `copyWith`, lens registry and resolver
        // surface the entity/state/value archetypes emit. A dispatch node is
        // abstract and carries none of it; its leaves each do.
        if (node.isConcreteLeaf) ...[
          _copyWithGetter(
            node,
            annotateOverride:
                node.superTypes.isNotEmpty &&
                _isCrosslibBase(node.superTypes.first),
          ),
          _equals(node, payload),
          _hashCode(node, payload),
        ] else if (crosslibBase) ...[
          _abstractCopyWithGetter(node),
        ],
      ]);

      final resolvePath = _resolvePaths[nodeMapKey(node)];
      if (resolvePath != null) c.methods.add(resolvePath);

      final registry = _lensRegistries[node.className];
      if (registry != null) c.fields.add(registry);
      final pointerConsts = _pointerConsts[nodeMapKey(node)];
      if (pointerConsts != null) c.fields.addAll(pointerConsts);

      // A getter the source COMPUTED (a body, not a stored field) is emitted
      // verbatim (issue #972), exactly as `PolymorphicClassEmitter` does: it
      // is the variant's documented invariant, and since an intent class
      // `implements` its ancestors it may be the only concrete implementation
      // of a member one of them declares. No parameters and no generic
      // parameters exist on a getter, so the body is the whole signature.
      for (final getter in node.computedGetters) {
        c.methods.add(
          Method((m) {
            m.type = MethodType.getter;
            m.name = getter.name;
            // A computed getter always carries a type: the resolver builds it
            // from the declaration's own return type. The `if (returnType !=
            // null)` this replaces was an equivalent mutant — an untyped getter
            // with an inferred body compiles and behaves identically, so no
            // assertion could ever observe it (AGENTS rule 14).
            m.returns = refer(_stripGeneratorPrefix(getter.returnType!));
            if (inheritedNames.contains(getter.name)) {
              m.annotations.add(refer('override'));
            }
            m.lambda = getter.bodyIsLambda;
            m.body = Code(getter.bodySource);
          }),
        );
      }
    });
  }

  /// The boundary codec every intent class decodes through (#232).
  ///
  /// Two decisions differ from the entity/value codec, both owned by the
  /// intent's replay contract:
  ///
  /// - `trustedConstructor: null` — intents construct through their plain
  ///   named-parameter constructor; they carry no `fromTrusted`.
  /// - `widenNumbers: false` — `ZorphyIntentDigest` keeps the int `2` and the
  ///   double `2.0` distinct, so a `num` field must decode value-exact or the
  ///   digest would change across `fromWire(intent.toWire())`.
  // `maxDepth: 64` matches the entity/value codec (issue #384): an intent can
  // sit in an entity's field, so the entity encodes it through THIS `toWire`
  // and both signatures must carry the same bound.
}
