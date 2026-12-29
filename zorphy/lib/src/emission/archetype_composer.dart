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
/// (ISSUE-0230): [LensEmitter] contributes the `static const <Name>Lenses lenses`
/// registry (spliced into each concrete class) plus the top-level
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
import 'package:dart_style/dart_style.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:zorphy_annotation/zorphy_annotation.dart' show ZorphyMock;

import '../common/name_type.dart';
import '../parser/polymorphic_ir.dart';
import 'emission_name_helpers.dart';
import '../plugin/plugin_context.dart';
import '../plugin/plugin_context_from_node.dart';
import '../plugin/zorphy_plugin.dart';
import 'intent_emitter.dart';
import 'mock_fixture_emitter.dart';
import 'wire_codec_table_emitter.dart';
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

part 'archetype_composer/patch_surface.dart';
part 'archetype_composer/node_helpers.dart';
part 'archetype_composer/walk_helpers.dart';
part 'archetype_composer/payload_helpers.dart';
part 'archetype_composer/compose_stages.dart';
part 'archetype_composer/class_fragments.dart';
part 'archetype_composer/compose_tail.dart';

/// Composes a resolved [PolymorphicIr] into the v3 source fragment of one
/// library.
///
/// When a [registry] is provided the composer routes every emitted class
/// through the plugin pipeline (#1461, option A — wire it up): a union root
/// through [ZorphyPlugin.transformClass] then
/// [ZorphyPlugin.transformUnionRoot], patches through
/// [ZorphyPlugin.transformPatch], descriptors through
/// [ZorphyPlugin.transformDescriptor], and everything else through
/// [ZorphyPlugin.transformClass]. An empty or null registry is the identity.
final class ArchetypeComposer {
  /// The plugin pipeline applied to every emitted class, or `null` for the
  /// plain emission (the default — byte-identical to no registry).
  final PluginRegistry? registry;

  /// Creates a composer with the default emission pipeline.
  const ArchetypeComposer({this.registry});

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
  ///
  /// [visibleNodeNames], when non-null, narrows the node names a field may be
  /// classified against to the ones the emitting library can actually address
  /// (see [visibleNodeNames] in `shared_part_builder.dart`): a hidden or
  /// shadowed archetype's name never turns an unrelated field into a nested
  /// node.
  ///
  /// [foreignMockContracts] names archetypes declared outside this run whose
  /// `<Name>MockData` the emitting library can name (see
  /// `foreignMockContracts` in `shared_part_builder.dart`): the mock seeder
  /// seeds such a field through that MockData instead of refusing it
  /// (arrrrny/zorphy#1262).
  String compose(
    PolymorphicIr ir, {
    PolymorphicIr? classIr,
    Set<String>? onlyNodeQualNames,
    Set<String>? visibleMockContracts,
    Set<String>? visibleNodeNames,
    Set<String> foreignMockContracts = const {},
    TrailingCommas? trailingCommas,
    Version? languageVersion,

    /// The owning library's imported/exported URIs, used to validate a
    /// registry's [ZorphyPlugin.requiredImports] (#1461). When `null` (a
    /// direct composer caller without builder context) the import validation
    /// is skipped; transforms still apply when [registry] is set.
    Set<String>? providedImportUris,
  }) {
    // A local, so the null check promotes (the public `registry` field
    // cannot be promoted — Dart non-promo public fields).
    final pluginRegistry = registry;

    if (ir.roots.isEmpty) return '';

    // Format every fragment with the consumer's formatter policy
    // (arrrrny/zorphy#1372): a `trailing_commas: preserve` consumer must not
    // receive the automated attached-multiline `all` registry its gate
    // rewrites to the expanded form. Null args keep the historical default
    // (automate at the latest language version) for direct callers.
    final emitter = ZorphyEmitter(
      trailingCommas: trailingCommas ?? TrailingCommas.automate,
      languageVersion: languageVersion,
      // The plugin seam (#1461): route emitted classes through the registry.
      // `null` registry = the identity transform (byte-identical emission).
      transformSpecs: pluginRegistry == null
          ? null
          : _pluginTransform(pluginRegistry, ir),
    );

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
    final knownNodes = _resolveKnownNodes(ir, codecRoots, visibleNodeNames);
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
    final pointerEmitter = JsonPointerEmitter(
      ir,
      localQualNames: onlyNodeQualNames,
    );
    final codec = BoundaryCodecEmitter(
      maxDepth: 64,
      pointerConstNames: pointerEmitter.pointerConstNames(),
      localQualNames: onlyNodeQualNames,
    );
    // The top-level per-node surfaces iterate `ir.nodes`; scope them to the
    // locally-emitted nodes when a filter is given (issue #278), so a
    // cross-library base's surfaces are not repeated into the leaf's library.
    final topLevelIr = _topLevelIr(ir, onlyNodeQualNames);
    _assertNoTopLevelNameCollisions(topLevelIr, ir, onlyNodeQualNames);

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
      localQualNames: onlyNodeQualNames,
    );
    final descriptorFields = descriptorGenerator.descriptorFields();
    final needsSentinel = _needsSentinel(ir, ownFields);
    fragments.addAll(
      _classFragments(
        ir: ir,
        classIr: classIr,
        onlyNodeQualNames: onlyNodeQualNames,
        ownFields: ownFields,
        payloads: payloads,
        knownNodes: knownNodes,
        codec: codec,
        resolvePaths: resolvePaths,
        lensRegistries: lensRegistries,
        descriptorFields: descriptorFields,
        pointerConsts: pointerConsts,
        pointerEmitter: pointerEmitter,
        visibleMockContracts: visibleMockContracts,
        foreignMockContracts: foreignMockContracts,
        needsSentinel: needsSentinel,
        localQualNames: onlyNodeQualNames,
        emitter: emitter,
      ),
    );
    // The sentinel declaration normally rides the first non-intent hierarchy,
    // but an intent-only library has none: its `copyWith` carriers still need
    // it (issue #1137), so the composer declares it once here instead.
    if (needsSentinel && codecRoots.isEmpty) {
      fragments.add(
        emitter.emitSpecs(
          const PolymorphicClassEmitter().sentinelDeclarations(),
        ),
      );
    }

    final codecNodes = <ZorphyNodeIr>[
      ...codecRoots.expand(_walkCodec),
      ...intentRoots.expand(_walk),
    ];
    _addCodecHelperFragments(
      fragments,
      codecNodes: codecNodes,
      payloads: payloads,
      knownNodes: knownNodes,
      topLevelIr: topLevelIr,
      onlyNodeQualNames: onlyNodeQualNames,
      emitter: emitter,
    );
    _addTopLevelSurfaceFragments(
      fragments,
      descriptorGenerator,
      emitter: emitter,
    );
    _addIntentFragments(
      fragments,
      ir,
      intentRoots,
      knownNodes,
      visibleMockContracts,
      foreignMockContracts: foreignMockContracts,
      resolvePaths: resolvePaths,
      lensRegistries: lensRegistries,
      pointerConsts: pointerConsts,
      localQualNames: onlyNodeQualNames,
      classIr: classIr,
      emitter: emitter,
    );
    _addUnionContractFragments(
      fragments,
      ir,
      ownFields,
      localQualNames: onlyNodeQualNames,
      classIr: classIr,
      emitter: emitter,
    );
    _addWireCodecTableFragments(
      fragments,
      ir,
      onlyNodeQualNames,
      emitter: emitter,
    );

    final composed = fragments
        .where((fragment) => fragment.isNotEmpty)
        .join('\n\n');

    // Required-import validation (#1461): a part file cannot carry imports,
    // so any required import the owning library does not provide becomes a
    // diagnostic comment in the part instead of a compile error or a silently
    // ignored directive. Skipped when no registry or no builder-provided
    // import set is available (direct composer callers).
    if (pluginRegistry == null || providedImportUris == null) return composed;
    return _withImportDiagnostics(
      composed,
      registry: pluginRegistry,
      ir: ir,
      providedImportUris: providedImportUris,
    );
  }

  /// Routes every emitted [Class] through the registry's typed hooks.
  ///
  /// Dispatch follows the plugin contract: a node name is an archetype class
  /// (union roots additionally through [ZorphyPlugin.transformUnionRoot]); a
  /// `<Node>Patch` goes to [ZorphyPlugin.transformPatch] and a
  /// `_<Node>Descriptor` to [ZorphyPlugin.transformDescriptor]; helper
  /// classes (the sentinel, etc.) are not nodes and pass through untouched.
  List<Spec> Function(List<Spec> specs)? _pluginTransform(
    PluginRegistry registry,
    PolymorphicIr ir,
  ) {
    final contexts = <String, PluginContext>{
      for (final node in ir.nodes.values)
        node.cleanName: pluginContextFromNode(node),
    };
    final nodeNames = contexts.keys.toSet();
    final unionRootNames = {
      for (final node in ir.nodes.values)
        if (node.isUnion && node.isSealedRoot) node.cleanName,
    };

    return (List<Spec> specs) => [
      for (final spec in specs)
        if (spec is Class)
          _routeClass(registry, spec, contexts, nodeNames, unionRootNames)
        else
          spec,
    ];
  }

  Spec _routeClass(
    PluginRegistry registry,
    Class spec,
    Map<String, PluginContext> contexts,
    Set<String> nodeNames,
    Set<String> unionRootNames,
  ) {
    final name = spec.name;
    // Node names win over the patch/descriptor conventions, so a hypothetical
    // archetype literally named `FooPatch` is still an archetype class.
    if (nodeNames.contains(name)) {
      final context = contexts[name]!;
      if (unionRootNames.contains(name)) {
        return registry.transformUnionRoot(
          registry.transformClass(spec, context),
          context,
        );
      }
      return registry.transformClass(spec, context);
    }
    if (name.endsWith('Patch')) {
      final base = name.substring(0, name.length - 'Patch'.length);
      if (nodeNames.contains(base)) {
        return registry.transformPatch(spec, contexts[base]!);
      }
    }
    if (name.startsWith('_') && name.endsWith('Descriptor')) {
      final base = name.substring(1, name.length - 'Descriptor'.length);
      if (nodeNames.contains(base)) {
        return registry.transformDescriptor(spec, contexts[base]!);
      }
    }
    return spec; // helper class — not an archetype surface
  }

  /// Prepends a diagnostic comment per required import the owning library
  /// does not provide (#1461).
  String _withImportDiagnostics(
    String output, {
    required PluginRegistry registry,
    required PolymorphicIr ir,
    required Set<String> providedImportUris,
  }) {
    final missing = <String>{};
    for (final node in ir.nodes.values) {
      final context = pluginContextFromNode(node);
      for (final plugin in registry.plugins) {
        for (final directive in plugin.requiredImports(context)) {
          if (!providedImportUris.contains(directive.url)) {
            missing.add(
              'plugin ${plugin.runtimeType} requires import '
              "'${directive.url}', which the owning library does not "
              'import; a zorphy part file cannot carry imports — add the '
              'import to the source library if the generated code needs it.',
            );
          }
        }
      }
    }
    if (missing.isEmpty) return output;
    final header = missing
        .map((m) => '// zorphy plugin diagnostic: $m')
        .join('\n');
    return '$header\n\n$output';
  }
}
