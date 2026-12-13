/// Composes the v3 archetype emitters into one library fragment (ISSUE-0223,
/// arrrrny/zorphy#223; matchers, morphing and generic hierarchies #231).
///
/// The closed v3 parser/emitter PRs (#177, #178, #188, #189, #190) each shipped
/// a tested `PolymorphicIr` consumer, but no production caller composed them:
/// the old generator registered only the legacy `@Zorphy`/`@Zorphy2` checkers,
/// so a real consumer's archetype-annotated class generated nothing. This
/// composer is the missing production wiring — the shared-part builder resolves the
/// library's [PolymorphicIr] and hands it here, and the returned fragment is
/// appended to the library's shared part.
///
/// The composition is archetype-aware, because the emitters own disjoint
/// class surfaces:
///
/// - **entity / state / value / union** — [PolymorphicClassEmitter] emits the
///   sealed/final class shape (generic hierarchies included since #231: the
///   emitter declares each node's type parameters, so `AsyncSlice<T>` and its
///   leaves compile), [BoundaryCodecEmitter] contributes the
///   `fromWire`/`toWire` members (spliced INTO those classes through the class
///   emitter's `extraMethods` hook — non-generic hierarchies only, because a
///   static member cannot reference class type parameters), and
///   [MockFixtureEmitter] emits the `<Name>MockData` seed builders.
///   [BoundaryCodecEmitter.helperSpecs] are emitted once per library, after
///   the hierarchies that call them.
/// - **union matchers and sibling morphing (#231)** —
///   [PolymorphicMatcherEmitter] emits the exhaustive `when`/`maybeWhen`
///   extension of every union root and [PolymorphicMorphingEmitter] the
///   `changeTo<Sibling>` extensions of every hierarchy with a sibling pair,
///   both UNCONDITIONALLY: no legacy `generateChangeTo` or property-helper
///   toggle exists in the v3 pipeline.
/// - **entity patches** — [PolymorphicPatchEmitter] emits the `<Root>Patch` /
///   `<Leaf>Patch` surface every `@ZorphyEntity` mock's `samplePatch()`
///   builds through: the sealed root patch plus one concrete patch per leaf
///   for a hierarchy, a single `ZorphyPatch<T>`-implementing class for a
///   standalone entity, and a REAL `<Intermediate>Patch` class for an
///   abstract intermediate (it extends the nearest patch base and carries the
///   intermediate's reachable fields, so its mock patches through it instead
///   of a typedef alias to the root). State/value/union hierarchies get no
///   patch: nothing in the composed surface references one.
/// - **intent** — [IntentEmitter] alone: it emits its own class declarations
///   (a second class emitter would duplicate every intent class) and its own
///   `toWire`/`fromWire` — the fromWire through the shared
///   [BoundaryCodecEmitter] with the intent constructor (#232) — so the
///   composer's codec loop must stay closed to intent roots or every intent
///   class would be declared twice. The composer still hands the codec the
///   intent NAMES as known nodes (#232): an intent-typed field on an entity
///   decodes through `<Intent>.fromWire` and encodes through its `toWire`.
///
/// Every non-intent node also receives the typed-lens and JSON-Pointer surface
/// (ISSUE-0230): [LensEmitter] contributes the `static const <Name>Lenses
/// lenses` registry (spliced into each concrete class) plus the top-level
/// `<Name>Lenses` accessor classes, and [JsonPointerEmitter] contributes the
/// `static ZorphyLens<T, Object?>? resolvePath(String)` resolver on every
/// non-generic node — sealed roots included. Both are IR-native: the legacy
/// `LensGenerator`/`JsonPointerGenerator` consume the analyzer's
/// `ClassMetadata`, which the v3 path never builds.
///
/// The output is a PART-FILE BODY: directive-free source the owning library
/// composes into its shared part. The fragment names `ZorphyEntityBase`,
/// `ZorphyBoundaryResult`, `ZorphyIntentDigest`, ... — all from
/// `package:zorphy_annotation/zorphy_annotation.dart`, which the owning
/// library already imports for the archetype annotations themselves.
library;

import 'package:code_builder/code_builder.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart' show ZorphyMock;

import '../common/name_type.dart';
import '../parser/polymorphic_ir.dart';
import 'intent_emitter.dart';
import 'mock_fixture_emitter.dart';
import 'boundary_codec_emitter.dart';
import 'entity_fields_generator.dart';
import 'emitter.dart';
import 'entity_descriptor_generator.dart';
import 'json_pointer_emitter.dart';
import 'lens_emitter.dart';
import 'polymorphic_class_emitter.dart';
import 'polymorphic_matcher_emitter.dart';
import 'polymorphic_morphing_emitter.dart';
import 'polymorphic_patch_emitter.dart';

/// Composes a resolved [PolymorphicIr] into the v3 source fragment of one
/// library.
final class ArchetypeComposer {
  /// Creates a composer with the default emission pipeline.
  const ArchetypeComposer();

  /// Emits every hierarchy in [ir] as one formatted source fragment, or an
  /// empty string when the library carries no archetype annotations — so the
  /// generator can append the result unconditionally.
  /// Emits every hierarchy in [ir] as one formatted source fragment, or an
  /// empty string when the library carries no archetype annotations — so the
  /// generator can append the result unconditionally.
  ///
  /// [onlyNodeQualNames], when non-null, restricts the TOP-LEVEL per-node
  /// surfaces (the `<Name>Lenses` / `<Name>Fields` / `_<Entity>Descriptor`
  /// classes, which iterate `ir.nodes`) to the named nodes (issue #278): a
  /// cross-library leaf is emitted from its own library with the base still in
  /// `ir.nodes` for the field merge and the `extends` edge, but the base's
  /// top-level surfaces belong to the base's library and must not be repeated
  /// here. The class/codec/patch/mock surfaces already walk from [ir.roots],
  /// so they are scoped by the roots the caller passes and need no filter.
  ///
  /// [visibleMockContracts], when non-null, names the CONCRETE nodes whose
  /// `<Name>MockData` the emitting library can actually NAME (the shared-part
  /// builder derives it from the library's import combinators): a contract the
  /// imports hide is not registered, so the mock seeder preserves its
  /// unseedable fallback instead of emitting a reference that cannot compile.
  String compose(
    PolymorphicIr ir, {
    Set<String>? onlyNodeQualNames,
    Set<String>? visibleMockContracts,
  }) {
    if (ir.roots.isEmpty) return '';

    final fragments = <String>[];

    // The boundary codec emits for generic hierarchies too (ZRP-009, #272):
    // `fromWire` RE-DECLARES the class type parameters on the static method
    // and takes one decoder per parameter, so a generic root now has a wire
    // surface. The CLASS surface is different — the class emitter declares the
    // node's type parameters, so every root composes.
    final codecRoots = <ZorphyNodeIr>[
      for (final root in ir.roots)
        if (root.archetype != ArchetypeKind.intent) root,
    ];
    final intentRoots = <ZorphyNodeIr>[
      for (final root in ir.roots)
        if (root.archetype == ArchetypeKind.intent) root,
    ];
    final ownFields = _ownFields(ir);
    final payloads = _payloads(ir);
    final knownNodes = <String>{};
    if (codecRoots.isNotEmpty) {
      // Every emitted class IS a codec node now (#232): the non-intent
      // hierarchies carry the codec's `fromWire`/`toWire`, and the intent
      // hierarchies carry `IntentEmitter`'s own `toWire` plus the `fromWire`
      // it emits through the shared codec — so an intent-typed field decodes
      // and encodes through the intent's boundary surface instead of
      // travelling as an unvalidated raw wire value. Generic-subtree nodes
      // are excluded for the fail-closed reason documented on the pruned
      // set: the codec emits no `fromWire` for them (static members cannot
      // reference class type parameters), so a field naming one must not
      // classify as a nested node either.
      knownNodes.addAll(<String>{
        for (final node in ir.nodes.values)
          if (!_underGeneric(node)) node.cleanName,
      });
      // A composed field may not NAME a pruned node: with the name absent
      // from [knownNodes] the codec would classify the field as a scalar and
      // write the raw object onto the wire — silently, because nothing fails
      // to compile. Refuse the generation loudly instead, the way the patch
      // surface refuses a root with no concrete subtypes.
      final prunedNames = <String>{
        for (final node in ir.nodes.values)
          if (_underGeneric(node)) node.cleanName,
      };
      for (final root in codecRoots) {
        for (final node in _walk(root)) {
          for (final field in node.fields) {
            if (prunedNames.contains(_wireTypeBase(field.type))) {
              throw ArgumentError.value(
                field.type,
                '${node.cleanName}.${field.name}',
                '${_wireTypeBase(field.type)} sits inside a generic subtree '
                    'the composer does not emit a codec for, so the codec has '
                    'no wire surface for it. Narrow the field to a non-generic '
                    'type or move it out of the composed hierarchy.',
              );
            }
          }
        }
      }
    }

    // `maxDepth` bounds BOTH directions (issue #384): the decode guard alone
    // left a self-referencing value graph free to overflow on the way out, so
    // the composed codec encodes under the same bound its `fromWire` decodes
    // with. 64 is the `fromWire` default, so the two halves always agree.
    //
    // The codec also takes the per-field JSON-Pointer constants' allocation
    // (arrrrny/zorphy#802): the decode side lives on the same class as the
    // declared `static const`, so it references the constant instead of
    // re-emitting the literal — one `'/field'` per field, not two (review
    // finding on #803).
    final pointerEmitter = JsonPointerEmitter(ir);
    final codec = BoundaryCodecEmitter(
      maxDepth: 64,
      pointerConstNames: pointerEmitter.pointerConstNames(),
    );
    // The top-level per-node surfaces iterate `ir.nodes`; scope them to the
    // locally-emitted nodes when a filter is given (issue #278), so a
    // cross-library base's surfaces are not repeated into the leaf's library.
    final topLevelIr = onlyNodeQualNames == null
        ? ir
        : PolymorphicIr(
            nodes: Map.unmodifiable({
              for (final entry in ir.nodes.entries)
                if (onlyNodeQualNames.contains(entry.key))
                  entry.key: entry.value,
            }),
            roots: ir.roots,
            diagnostics: ir.diagnostics,
          );
    // A concrete leaf's `copyWith` getter names a top-level
    // `<Class>CopyWith` interface (issue #432). That interface is a top-level
    // declaration, so its name must not collide with a model class emitted in
    // the SAME library: a model literally named `$TaskCopyWith` beside `$Task`
    // cleans to `TaskCopyWith` — the exact name `$Task`'s interface takes — and
    // the library fails `duplicate_definition` (review finding on #436). Refuse
    // generation loudly, the way the pruned-field check above does, instead of
    // emitting a library that cannot compile. Scoped to the locally-emitted
    // nodes (`topLevelIr`), so a cross-library base's name in another library
    // is not counted here.
    final localModelNames = <String>{
      for (final node in topLevelIr.nodes.values) node.cleanName,
    };
    // Build the candidate leaf set from the SAME walk the class emitter uses —
    // `emittableLeaves` per non-intent root — intersected with the locally
    // emitted nodes (`topLevelIr`). A leaf the emitter prunes (a non-generic
    // child of a generic root, rejected by `isEmittableChild`) never emits its
    // `<Name>CopyWith` interface, so its name cannot collide with a local
    // model; running the guard over every IR leaf would reject a library that
    // generated before this change (review finding on #437).
    final emittedLeafQualNames = <String>{
      for (final root in ir.roots)
        if (root.archetype != ArchetypeKind.intent)
          for (final leaf
              in root.isConcreteLeaf
                  ? [root]
                  : PolymorphicClassEmitter.emittableLeaves(root))
            leaf.qualifiedName,
    };
    for (final node in topLevelIr.nodes.values) {
      if (!emittedLeafQualNames.contains(node.qualifiedName)) continue;
      final interfaceName = '${node.cleanName}CopyWith';
      if (localModelNames.contains(interfaceName)) {
        throw ArgumentError.value(
          node.cleanName,
          'copyWith interface',
          'the generated `$interfaceName` interface collides with a model '
              'class of the same name in this library, so the library would '
              'not compile (duplicate_definition). Rename the model so no '
              'class is named `<OtherClass>CopyWith`.',
        );
      }
    }
    // The `<Entity>Indexes` registry (issue #996) is a top-level class emitted
    // once per indexed entity root. A model class of the same name in this
    // library would be a `duplicate_definition` in the generated output.
    for (final node in topLevelIr.nodes.values) {
      if (node.archetype != ArchetypeKind.entity) continue;
      if (node.superTypes.isNotEmpty || node.typeParameters.isNotEmpty) {
        continue;
      }
      if (node.indexes.isEmpty) continue;
      final registryName = '${node.cleanName}Indexes';
      if (localModelNames.contains(registryName)) {
        throw ArgumentError.value(
          node.cleanName,
          'indexes registry',
          'the generated `$registryName` class collides with a model class '
              'of the same name in this library, so the library would not '
              'compile (duplicate_definition). Rename the model so no class '
              'is named `<OtherClass>Indexes`.',
        );
      }
    }
    // The lens + JSON-Pointer surfaces (ISSUE-0230) are IR-native: they read
    // the whole graph, not one hierarchy, because a node's resolver dispatches
    // into its subtypes and nested types. Compute them once per library.
    final resolvePaths = pointerEmitter.resolvePathMethods();
    // The per-field JSON-Pointer constants (arrrrny/zorphy#802): one
    // `static const <field>Pointer` per visible field, spliced into the same
    // class the resolver/lens/descriptor reference it from.
    final pointerConsts = pointerEmitter.pointerConstFields();
    final lensRegistries = const LensEmitter().registryFields(ir);
    // The `ZorphyEntityDescriptor` surface (issue #251): one static registry
    // field spliced into each emittable entity, plus the top-level
    // `_<Entity>Descriptor` classes appended after the entities that own the
    // field. IR-native like the lens pair above.
    //
    // The descriptor takes the same per-field JSON-Pointer allocation the
    // entity class declares (#802/#803): a key violation reports its component
    // through `static const <field>Pointer` instead of re-emitting the literal.
    final descriptorGenerator = EntityDescriptorGenerator(
      topLevelIr,
      pointerConstNames: pointerEmitter.pointerConstNames(),
    );
    final descriptorFields = descriptorGenerator.descriptorFields();
    // `_sentinel` backs the leaf `copyWith` clear-a-nullable-field path. It
    // is a library-level declaration, so it is emitted only when some
    // emitted leaf's payload actually carries a nullable field — otherwise
    // it is an `unused_element` warning in a consumer whose fields are all
    // non-nullable.
    var needsSentinel = false;
    for (final root in ir.roots) {
      if (root.archetype == ArchetypeKind.intent) continue;
      final leaves = [
        if (root.isConcreteLeaf)
          root
        else
          ...PolymorphicClassEmitter.emittableLeaves(root),
      ];
      for (final leaf in leaves) {
        // The sentinel backs a leaf `copyWith` only for the fields that leaf
        // actually emits — its EFFECTIVE set after same-name overrides, where
        // the leaf's own declaration replaces an inherited one. Scanning every
        // ancestor field would force the declaration for a hierarchy whose only
        // nullable/dynamic field is overridden by a non-nullable leaf field,
        // leaving an unreferenced `_sentinel` (`unused_element`) in the library
        // (review finding on #435). Mirror `_withInheritedFields`: farthest
        // ancestor first, nearer overwriting farther, the leaf's own last.
        final effectiveFields = <String, PolymorphicField>{};
        for (final owner in leaf.superTypes.reversed) {
          for (final field
              in ownFields[owner.className] ?? const <PolymorphicField>[]) {
            if (leaf.isComputedMember(field.name)) continue;
            effectiveFields[field.name] = field;
          }
        }
        for (final field
            in ownFields[leaf.className] ?? const <PolymorphicField>[]) {
          effectiveFields[field.name] = field;
        }
        // A plain `dynamic` field also backs the sentinel: it admits null
        // even without a source `?`, and `copyWith` gives it the same
        // three-way clear/keep semantics as a nullable field (#433).
        final hasNullable = effectiveFields.values.any(
          (field) =>
              field.isNullable || PolymorphicClassEmitter.isDynamicField(field),
        );
        if (hasNullable) {
          needsSentinel = true;
          break;
        }
      }
      if (needsSentinel) break;
    }
    var firstRoot = true;
    for (final root in ir.roots) {
      // Intents emit their own class surface through [IntentEmitter] below.
      if (root.archetype == ArchetypeKind.intent) continue;
      final extraMethods = <String, List<Method>>{};
      final extraFields = <String, List<Field>>{};
      // `_walkCodec` yields every node that receives a codec — generic nodes
      // included since ZRP-009 (#272). The lens / resolver / descriptor maps
      // are keyed by className and stay null for a generic node (those
      // surfaces are still fail-closed on generics), so only the codec methods
      // are added for one.
      for (final node in _walkCodec(root)) {
        // Issue #310 (review finding): the compat aliases `fromJson`/`toJson`
        // must not collide with a user member of the same name forwarded by
        // `PolymorphicClassEmitter._emitUserMembers` onto a union root. A
        // collision is either `duplicate_definition` (two statics) or
        // `conflicting_static_and_instance` (a user static `toJson` against
        // the generated instance `toJson()`), breaking libraries that compile
        // today. Follow the #271 §3.4 convention — the author's own member
        // always survives — so the GENERATED alias yields here. Apply the same
        // rule to both aliases; `fromWire`/`toWire` are reserved names and are
        // deliberately left untouched.
        final userMemberNames = {
          for (final member in node.userMembers) member.name,
        };
        final methods = <Method>[
          ...codec
              .emitJsonAliases(node, payloads, additionalNodes: knownNodes)
              .where(
                (m) =>
                    (m.name != 'fromJson' && m.name != 'toJson') ||
                    !userMemberNames.contains(m.name),
              ),
        ];
        final resolvePath = resolvePaths[node.className];
        if (resolvePath != null) methods.add(resolvePath);
        extraMethods[node.className] = methods;
        final registry = lensRegistries[node.className];
        if (registry != null) extraFields[node.className] = [registry];
        final descriptor = descriptorFields[node.className];
        if (descriptor != null) {
          extraFields[node.className] = [
            ...extraFields[node.className] ?? const [],
            descriptor,
          ];
        }
        // The per-field pointer constants (arrrrny/zorphy#802) append LAST so
        // neither the lens registry nor the descriptor assignment above drops
        // them.
        final pointerConst = pointerConsts[node.className];
        if (pointerConst != null) {
          extraFields[node.className] = [
            ...extraFields[node.className] ?? const [],
            ...pointerConst,
          ];
        }
      }
      // A generic DISPATCH node receives no codec at all (_walkCodec prunes
      // its subtree), yet every emitted class declares
      // `ZorphyBoundedWireEncodable` (#1041: the capability is an opt-in
      // interface, never a member of the marker). Satisfy it for
      // EVERY pruned dispatch node, not only a generic ROOT: a generic
      // dispatch child of a non-generic root (e.g. `Node` -> `sealed class
      // Box<T>` -> `final class Filled<T>`) is pruned the same way, and its
      // concrete leaves are still emitted. A sealed/abstract node declares
      // `toWire` abstractly, and a concrete leaf gets the codec body WITHOUT
      // encoder parameters (its hierarchy has no codec to forward one from),
      // so a `T` value falls back to the runtime archetype guard instead of
      // assuming `T` has `toWire`.
      void satisfyWire(ZorphyNodeIr node) {
        extraMethods[node.className] = [
          if (node.isConcreteLeaf)
            codec.toWire(
              node,
              payloads,
              additionalNodes: knownNodes,
              // `toWire`'s `maxDepth` parameter shadows the emitter field
              // of the same name, so the bound must be forwarded explicitly
              // or the depth guard would read a parameter the signature
              // does not declare.
              maxDepth: codec.maxDepth,
              encoderParameters: const [],
            )
          else
            Method((m) {
              m
                ..name = 'toWire'
                ..returns = refer('Map<String, Object?>')
                // The exact interface signature: a bare `toWire()` would be
                // an invalid override of the bounded one.
                ..optionalParameters.addAll([
                  Parameter((p) {
                    p
                      ..name = 'depth'
                      ..named = true
                      ..type = refer('int')
                      ..defaultTo = const Code('0');
                  }),
                  Parameter((p) {
                    p
                      ..name = 'maxDepth'
                      ..named = true
                      ..type = refer('int')
                      ..defaultTo = Code('${codec.maxDepth ?? 64}');
                  }),
                ]);
            }),
        ];
        for (final child in node.directSubTypes) {
          if (!PolymorphicClassEmitter.isEmittableChild(child, node)) {
            continue;
          }
          satisfyWire(child);
        }
      }

      void satisfyPrunedGenerics(ZorphyNodeIr node) {
        // The node already received a codec (#1060 generalized the dispatch
        // codec to generic nodes): never clobber it with the fail-closed
        // stub, and its emittable children were walked with it.
        if (extraMethods.containsKey(node.className)) return;
        if (node.typeParameters.isNotEmpty && !node.isConcreteLeaf) {
          satisfyWire(node);
          return;
        }
        for (final child in node.directSubTypes) {
          if (!PolymorphicClassEmitter.isEmittableChild(child, node)) {
            continue;
          }
          satisfyPrunedGenerics(child);
        }
      }

      satisfyPrunedGenerics(root);
      fragments.add(
        const PolymorphicClassEmitter().emit(
          root: root,
          fields: ownFields,
          extraMethods: extraMethods,
          extraFields: extraFields,
          // The `_sentinel` declarations are one-per-library: only the first
          // hierarchy carries them, or the duplicates are a compile error.
          includeSentinelDeclarations: firstRoot && needsSentinel,
        ),
      );
      firstRoot = false;
      // The patch and mock surfaces stay fail-closed on a generic root:
      // no patch can name its type parameter, and the mock emitter skips
      // generic nodes anyway.
      if (root.typeParameters.isEmpty) {
        if (root.archetype == ArchetypeKind.entity ||
            root.archetype == ArchetypeKind.state) {
          fragments.add(
            _emitEntityPatches(
              root,
              ir,
              nodeTypes: knownNodes,
              pointerConstNames: pointerEmitter.pointerConstNames(),
            ),
          );
        }
        fragments.add(
          MockFixtureEmitter().emit(
            root,
            mockSeeds: _mockSeedsFor(root),
            knownContracts: _mockContracts(ir, visibleMockContracts),
          ),
        );
      }
    }
    // The codec's shared helpers are emitted ONCE per library — a second
    // copy is a duplicate-definition error — and only the helpers the
    // library's field shapes actually call, or the unreferenced ones are
    // `unused_element` warnings in the consumer's analysis. Every node that
    // RECEIVES a codec counts: the non-intent hierarchies and, since #232,
    // the intent hierarchies whose `fromWire` calls the same helpers (their
    // fields are the resolver's canonical JSON allowlist, so `DateTime`
    // — rejected by ZORPHY_E004 before any emission — can never select
    // `_boundaryDateTime` from here).
    final codecNodes = <ZorphyNodeIr>[
      ...codecRoots.expand(_walkCodec),
      ...intentRoots.expand(_walk),
    ];
    if (codecNodes.isNotEmpty) {
      // Intent decoders disable numeric widening (#232), so their `num`
      // fields select `_boundaryAs<num>` rather than `_boundaryDouble`.
      // Tell helper selection which nodes those are: classifying every node
      // with the entity/value configuration would omit `_boundaryAs` from a
      // library whose only numeric field is an intent's (#242 review).
      final noWidenClassNames = {
        for (final node in codecNodes)
          if (node.archetype == ArchetypeKind.intent) node.className,
      };
      fragments.add(
        ZorphyEmitter.shared.emitSpecs(
          BoundaryCodecEmitter.usedHelperSpecs(
            codecNodes,
            payloads,
            additionalNodes: knownNodes,
            noWidenClassNames: noWidenClassNames,
          ),
        ),
      );
      // The `<Name>Lenses` accessor classes are top-level, one per concrete
      // node, emitted once per library after the classes that own the registry
      // field referencing them (ISSUE-0230).
      final lensClasses = const LensEmitter().lensClasses(topLevelIr);
      if (lensClasses.isNotEmpty) {
        fragments.add(ZorphyEmitter.shared.emitSpecs(lensClasses));
      }
      // The `<Name>Fields` descriptor classes ride the same seam (issue
      // #247): top-level, one per concrete entity/value node, emitted once
      // per library — they name the node's `copyWith` and the
      // `ZorphyField`/`ZorphyLens` runtime types the owning library imports.
      final fieldsClasses = const EntityFieldsGenerator().fieldsClasses(
        topLevelIr,
      );
      if (fieldsClasses.isNotEmpty) {
        fragments.add(ZorphyEmitter.shared.emitSpecs(fieldsClasses));
      }
    }

    // The `_<Entity>Descriptor` classes (issue #251) are top-level, one per
    // emittable entity, emitted once per library after the entity classes that
    // own the `descriptor` registry field referencing them.
    final descriptorClasses = descriptorGenerator.descriptorClasses();
    if (descriptorClasses.isNotEmpty) {
      fragments.add(ZorphyEmitter.shared.emitSpecs(descriptorClasses));
    }

    // The `<Entity>Indexes` registries (issue #996) are top-level too, and
    // follow the descriptors that return them: each holds the declared
    // `ZorphyIndex` constants and the erased component fields they reference.
    final indexesClasses = descriptorGenerator.indexesClasses();
    if (indexesClasses.isNotEmpty) {
      fragments.add(ZorphyEmitter.shared.emitSpecs(indexesClasses));
    }

    // Intent hierarchies emit their own class surface (see the library doc) —
    // now WITH the validated `fromWire` (#232) — plus their mock-first
    // fixtures: deterministic `<Intent>MockData` seeds across every concrete
    // leaf and `<Intent>WireFixtures.validMap/corruptMaps`, the same surface
    // every non-intent root already receives.
    final intents = IntentEmitter(knownNodes: knownNodes).emitIntents(ir);
    if (intents.isNotEmpty) fragments.add(intents);
    for (final root in intentRoots) {
      fragments.add(
        MockFixtureEmitter().emit(
          root,
          mockSeeds: _mockSeedsFor(root),
          knownContracts: _mockContracts(ir, visibleMockContracts),
        ),
      );
    }

    // Issue #231 — the rest of the union contract, unconditional:
    // `when`/`maybeWhen` matchers on the union roots and `changeTo<Sibling>`
    // morphing on every hierarchy with a sibling pair. Neither rides a
    // `generate*` toggle.
    const matcher = PolymorphicMatcherEmitter();
    for (final root in ir.roots) {
      final fragment = matcher.emit(root: root, fields: ownFields);
      if (fragment.isNotEmpty) fragments.add(fragment);
    }
    const morphing = PolymorphicMorphingEmitter();
    for (final root in ir.roots) {
      if (root.archetype == ArchetypeKind.intent) continue;
      final fragment = morphing.emit(root: root, fields: ownFields);
      if (fragment.isNotEmpty) fragments.add(fragment);
    }

    return fragments.where((fragment) => fragment.isNotEmpty).join('\n\n');
  }

  /// The patch surface of one `@ZorphyEntity` hierarchy (ISSUE-0223).
  ///
  /// `MockFixtureEmitter.samplePatch()` builds through `<Name>Patch` fluent
  /// builders, so the composed library must carry them:
  ///
  /// - a hierarchy emits the sealed `<Root>Patch` + `<Root>SharedPatch` and
  ///   one concrete `<Leaf>Patch` per concrete leaf (each extends the root
  ///   patch, so the root mock's delegation to a leaf patch type-checks);
  /// - a standalone entity (no subtypes) emits a single concrete
  ///   `<Name>Patch` implementing `ZorphyPatch<<Name>>` — there is no root
  ///   patch to extend;
  /// - an abstract intermediate emits its own `<Intermediate>Patch` class:
  ///   it extends the nearest patch base (root or intermediate) and declares
  ///   the intermediate's reachable fields, so those fields are patchable
  ///   through the intermediate surface and leaves below extend IT.
  String _emitEntityPatches(
    ZorphyNodeIr root,
    PolymorphicIr ir, {
    Set<String> nodeTypes = const {},
    Map<String, Map<String, String>> pointerConstNames = const {},
  }) {
    final emitter = PolymorphicPatchEmitter(nodeTypes: nodeTypes);
    // A generic entity has no compilable patch surface: `T` would be an
    // unbound type parameter in `BoxPatch` and in `ZorphyPatch<Box>`. Fail
    // closed the same way `MockFixtureEmitter` does for generic nodes — that
    // emitter skips the node entirely, so no `samplePatch()` will reference a
    // patch we did not emit.
    if (root.typeParameters.isNotEmpty) return '';
    // A childless root is its own concrete leaf (the resolver's rule), so
    // "standalone" is read off the ROOT, not off a leaf walk — a walk would
    // answer `[root]` and emit a hierarchy whose one subtype patch extends
    // itself.
    if (root.isConcreteLeaf) {
      return emitter.emitStandalone(
        name: root.cleanName,
        fields: _patchFields(root.fields, ir),
        pointerConstNames: pointerConstNames[root.className] ?? const {},
      );
    }
    final leaves = _concreteLeaves(root);
    if (leaves.isEmpty) return '';

    final fragments = <String>[
      emitter.emitRoot(
        rootName: root.cleanName,
        fields: _patchFields(root.fields, ir),
        pointerConstNames: pointerConstNames[root.className] ?? const {},
        subtypeNames: [for (final leaf in leaves) leaf.cleanName],
        subtypeFieldTypes: {
          for (final leaf in leaves)
            leaf.cleanName: {
              // The full inherited payload, not just the leaf's own fields:
              // the shared `apply` arm writes every field it maps, including
              // ones a leaf inherits without redeclaring. `_payloadFields`
              // keeps the nearest declaration of a name, so a narrowed
              // inherited type wins and `apply` type-checks against the
              // leaf's `copyWith`.
              for (final field in _payloadFields(leaf))
                field.name: field.emitsQuestionMark
                    ? '${field.type}?'
                    : field.type,
            },
        },
      ),
    ];

    final rootFieldNames = [for (final field in root.fields) field.name];

    // Emit the patch surface depth-first. Each level carries the patch base its
    // children extend (the root patch at the top, the nearest intermediate
    // patch below) and the field names declared at or above it (so a child
    // marks those `@override`). An abstract intermediate gets a REAL patch
    // class carrying its own fields — not a typedef alias — so its fields are
    // patchable through the intermediate surface (#229 §3).
    void walk(
      ZorphyNodeIr node,
      String basePatchName,
      List<String> inheritedFieldNames,
    ) {
      for (final child in node.directSubTypes) {
        if (child.typeParameters.isNotEmpty) continue;
        final childPatchName = '${child.cleanName}Patch';
        final childOwnNames = [for (final field in child.fields) field.name];
        final childInherited = [...inheritedFieldNames, ...childOwnNames];
        if (child.isConcreteLeaf) {
          fragments.add(
            emitter.emitSubtypePatch(
              subtypeName: child.cleanName,
              rootName: root.cleanName,
              fields: _patchFields(_payloadFields(child), ir),
              sharedFields: inheritedFieldNames,
              basePatchName: basePatchName,
              pointerConstNames: pointerConstNames[child.className] ?? const {},
            ),
          );
        } else {
          // A real intermediate patch: it extends the nearest patch base and
          // carries the intermediate's own fields, and the leaves below extend
          // IT. `apply` dispatches to those leaves through their `copyWith`.
          final leaves = _concreteLeaves(child);
          fragments.add(
            emitter.emitIntermediatePatch(
              name: child.cleanName,
              rootName: root.cleanName,
              basePatchName: basePatchName,
              fields: _patchFields(_payloadFields(child), ir),
              sharedFields: inheritedFieldNames,
              pointerConstNames: pointerConstNames[child.className] ?? const {},
              leafNames: [for (final leaf in leaves) leaf.cleanName],
              leafFieldTypes: {
                for (final leaf in leaves)
                  leaf.cleanName: {
                    // The leaf's OWN payload, not the intermediate's: the
                    // intermediate `apply` dispatches through each leaf's
                    // `copyWith`, so a leaf that covariantly narrows an
                    // inherited field must be cast to ITS declared type —
                    // the same rule `_sharedApplyMethod` follows for the
                    // root's shared patch.
                    for (final field in _payloadFields(leaf))
                      field.name: field.emitsQuestionMark
                          ? '${field.type}?'
                          : field.type,
                  },
              },
            ),
          );
          walk(child, childPatchName, childInherited);
        }
      }
    }

    walk(root, '${root.cleanName}Patch', rootFieldNames);
    return fragments.join('\n\n');
  }

  /// Every concrete leaf BELOW [node], depth-first. Only meaningful for a
  /// hierarchy — a standalone root is its own leaf and never reaches this.
  List<ZorphyNodeIr> _concreteLeaves(ZorphyNodeIr node) {
    final out = <ZorphyNodeIr>[];
    void walk(ZorphyNodeIr current) {
      // Generic nodes (and everything below them) are not emittable: a
      // patch cannot declare their type parameter, and the mock emitter
      // skips the same subtree.
      if (current.typeParameters.isNotEmpty) return;
      if (current.isConcreteLeaf) {
        out.add(current);
        return;
      }
      for (final child in current.directSubTypes) {
        walk(child);
      }
    }

    walk(node);
    return out;
  }

  /// The whole payload of [node] — own fields first, then each ancestor's,
  /// the first declaration of a name winning (a covariant redeclaration keeps
  /// the leaf's narrowed type).
  List<ZorphyFieldIr> _payloadFields(ZorphyNodeIr node) {
    final seen = <String>{};
    final payload = <ZorphyFieldIr>[];
    for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
      for (final field in owner.fields) {
        if (node.isComputedMember(field.name)) continue;
        if (seen.add(field.name)) payload.add(field);
      }
    }
    return payload;
  }

  /// IR fields as the `NameTypeClassComment` shape the patch emitter takes,
  /// nullability folded into the type spelling.
  List<NameTypeClassComment> _patchFields(
    List<ZorphyFieldIr> fields,
    PolymorphicIr ir,
  ) => [
    for (final field in fields)
      NameTypeClassComment(
        field.name,
        field.emitsQuestionMark ? '${field.type}?' : field.type,
        '',
        isEnum: field.isEnum,
        enumElementTypes: field.enumElementTypes,
        elementKey: _elementKeyFor(field, ir),
        wireName: field.wireName,
        ignore: field.isIgnored,
      ),
  ];

  /// The identity member a `List<E>` field's element type exposes, or `null`
  /// when the element has no stable identity.
  ///
  /// A Zorphy entity with a principal key answers `principalKey`, so the
  /// emitted patch diffs the list with `ListPatchDelta.diffKeyed` instead of
  /// replacing it wholesale (#1001). A list of primitives or an unkeyed
  /// element type keeps the wholesale replacement.
  static String? _elementKeyFor(ZorphyFieldIr field, PolymorphicIr ir) {
    final type = field.type;
    if (!type.startsWith('List<') || !type.endsWith('>')) return null;
    final open = type.indexOf('<');
    if (open < 0) return null;
    final element = type.substring(open + 1, type.length - 1).trim();
    if (element.endsWith('?')) return null;
    final node = ir.nodeFor(element.replaceAll(r'$', ''));
    if (node == null || node.principalKeyFields.isEmpty) return null;
    return 'principalKey';
  }

  /// Whether [node] sits under a generic ancestor (itself included).
  ///
  /// A node under a generic ancestor is pruned WITH that ancestor: the class
  /// emitter, the codec and the mock seeder never declare its surface, so a
  /// field naming it must not be classified as a nested node either.
  bool _underGeneric(ZorphyNodeIr node) {
    if (node.typeParameters.isNotEmpty) return true;
    for (final ancestor in node.superTypes) {
      if (_underGeneric(ancestor)) return true;
    }
    return false;
  }

  /// Every CONCRETE node name whose `<Name>MockData` this composition can seed
  /// into.
  ///
  /// A mock seed may recurse into any of them, whichever root owns the field
  /// and wherever the node sits: the whole graph is resolved together, each
  /// library emits its own nodes' MockData into its own shared part, and a
  /// library that can name the type can import that part. Reading only
  /// [PolymorphicIr.roots] would miss a union root declared in an imported
  /// library (zorphy#1084); the generic-subtree pruning is the same one the
  /// codec applies, so a pruned node is never named.
  ///
  /// [visible] narrows the set to the factories the emitting library can
  /// actually NAME (see [compose]'s `visibleMockContracts`): importing a
  /// library with a `show`/`hide` combinator can expose a node's class while
  /// hiding its MockData, and registering it anyway emits source that cannot
  /// compile.
  Set<String> _mockContracts(PolymorphicIr ir, Set<String>? visible) => {
    for (final node in ir.nodes.values)
      if (!_underGeneric(node) &&
          (visible == null || visible.contains(node.cleanName)))
        node.cleanName,
  };

  /// The `@ZorphyMock` hints of [root]'s hierarchy, keyed by field name
  /// (zorphy#1073).
  ///
  /// The emitter's `mockSeeds` map is name-keyed across the whole hierarchy,
  /// so a name carrying two DIFFERENT hints on two nodes is ambiguous: it is
  /// left out of the map and each node's own [ZorphyFieldIr.mockHint] decides.
  Map<String, ZorphyMock> _mockSeedsFor(ZorphyNodeIr root) {
    final seeds = <String, ZorphyMock>{};
    final ambiguous = <String>{};
    for (final node in _walk(root)) {
      for (final field in node.fields) {
        final hint = field.mockHint;
        if (hint == null || ambiguous.contains(field.name)) continue;
        final existing = seeds[field.name];
        if (existing == null) {
          seeds[field.name] = hint;
        } else if (existing.preset != hint.preset ||
            existing.example != hint.example) {
          seeds.remove(field.name);
          ambiguous.add(field.name);
        }
      }
    }
    return seeds;
  }

  /// Every emittable node of [root]'s hierarchy, depth-first pre-order.
  ///
  /// A generic node (and everything below it) is pruned: neither the class
  /// emitter nor the codec declares type parameters, so emitting it would
  /// leave `T` unbound in the generated library. This is the same fail-closed
  /// rule the patch and mock surfaces apply.
  Iterable<ZorphyNodeIr> _walk(ZorphyNodeIr root) sync* {
    if (root.typeParameters.isNotEmpty) return;
    yield root;
    for (final child in root.directSubTypes) {
      yield* _walk(child);
    }
  }

  /// Every node of [root]'s hierarchy that RECEIVES a codec, depth-first
  /// pre-order — a generic concrete LEAF included (ZRP-009, #272).
  ///
  /// This is [_walk] relaxed for the codec surface only: a generic concrete
  /// leaf now emits a codec-parameterized `fromWire`/`toWire`, so it is no
  /// longer pruned. A generic DISPATCH node (a sealed/abstract generic root)
  /// still has no wire surface — its `fromWire` would have to forward the
  /// decoders to a leaf's own re-declared static, which the IR cannot express
  /// — so it is pruned WITH its subtree, exactly as before #272. A child the
  /// class emitter cannot declare under its parent
  /// ([PolymorphicClassEmitter.isEmittableChild]) is pruned too. The lens /
  /// resolver / descriptor surfaces keep using [_walk] and stay fail-closed on
  /// every generic node.
  Iterable<ZorphyNodeIr> _walkCodec(ZorphyNodeIr root) sync* {
    yield root;
    for (final child in root.directSubTypes) {
      if (!PolymorphicClassEmitter.isEmittableChild(child, root)) continue;
      yield* _walkCodec(child);
    }
  }

  /// The bare class name a field's declared type may reference, for the
  /// pruned-node guard: nullability stripped, a `List<T>`'s element and a
  /// `Map<K, V>`'s value unwrapped one level (the shapes `_classify`
  /// recurses into), everything else taken as written.
  String _wireTypeBase(String type) {
    var base = type;
    if (base.endsWith('?')) base = base.substring(0, base.length - 1);
    if (base.startsWith('List<') && base.endsWith('>')) {
      base = base.substring(5, base.length - 1);
    } else if (base.startsWith('Map<') && base.endsWith('>')) {
      final arguments = base.substring(4, base.length - 1).split(', ');
      base = arguments.length == 2 ? arguments[1] : base;
    }
    if (base.endsWith('?')) base = base.substring(0, base.length - 1);
    return base;
  }

  /// Each node's OWN declared fields, keyed by `className` — the shape
  /// [PolymorphicClassEmitter] expects (it unions the ancestors itself).
  Map<String, List<PolymorphicField>> _ownFields(PolymorphicIr ir) => {
    for (final node in ir.nodes.values)
      node.className: <PolymorphicField>[
        for (final field in node.fields)
          PolymorphicField(
            name: field.name,
            type: field.type,
            isNullable: field.isNullable,
            suppressQuestionMark: field.suppressQuestionMark,
            isRedacted: field.isRedacted,
            constructorDefault: field.constructorDefault,
            staticMemberNames: field.staticMemberNames,
          ),
      ],
  };

  /// Each node's FULL payload (own + inherited, nearest-first, first
  /// declaration of a name winning), keyed by `className` — the shape
  /// [BoundaryCodecEmitter] expects: a leaf decodes every field its
  /// `fromTrusted` constructor takes, inherited ones included.
  ///
  /// An inherited field arrives spelled in the DECLARING node's scope: a union
  /// root's `T get payload` reaches `$Closed<U>` as type `T`, but `T` is not a
  /// type there — the generated class redeclares the field in its OWN scope
  /// (`final U payload`, see `PolymorphicClassEmitter._withInheritedFields`)
  /// and its `fromWire<U>`/`toWire` re-declare the type parameters `<U>`. So
  /// the type text is rebound POSITIONALLY into the receiving node's scope,
  /// exactly as the class emitter and the `extends` clause do
  /// (`Closed<U> extends Envelope<U>`); left alone it emits `_boundaryAs<T>`
  /// inside a method that declares `<U>` — `undefined_class` at analysis time,
  /// and an `invalid_override` on `toWire`'s encoder parameter.
  Map<String, List<BoundaryField>> _payloads(PolymorphicIr ir) {
    final result = <String, List<BoundaryField>>{};
    for (final node in ir.nodes.values) {
      final nodeParameters = PolymorphicClassEmitter.bareParameterNames(
        node.typeParameters,
      );
      final seen = <String>{};
      final payload = <BoundaryField>[];
      for (final owner in <ZorphyNodeIr>[node, ...node.superTypes]) {
        final ownerParameters = PolymorphicClassEmitter.bareParameterNames(
          owner.typeParameters,
        );
        for (final field in owner.fields) {
          if (node.isComputedMember(field.name)) continue;
          if (seen.add(field.name)) {
            payload.add(
              BoundaryField(
                name: field.name,
                type: PolymorphicClassEmitter.substituteTypeParameters(
                  field.emitsQuestionMark ? '${field.type}?' : field.type,
                  ownerParameters,
                  nodeParameters,
                ),
                isEnum: field.isEnum,
                enumElementTypes: field.enumElementTypes,
                wireElementTypes: field.wireElementTypes,
                wireName: field.wireName,
                ignore: field.isIgnored,
                defaultValue:
                    PolymorphicClassEmitter.portableConstructorDefault(
                      field.constructorDefault,
                      selfLowered: node.cleanName,
                      staticMemberNames: field.staticMemberNames,
                    ),
              ),
            );
          }
        }
      }
      result[node.className] = payload;
    }
    return result;
  }
}
