The v3 pipeline resolves a library into a single `PolymorphicIr` and then has to turn that graph into one compilable Dart part file. **Archetype composition** is the layer that decides *which* generated surface each archetype receives, *in what order* the fragments appear, and *what may appear only once* per library. This page documents `ArchetypeComposer` as the single production seam where every `code_builder` emitter is wired together, the traversal rules that decide which nodes get emitted at all, and the fail-closed guards that refuse generation rather than emit a library that cannot compile. It assumes you have already read [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution) and [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts).

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L1-L63), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L105-L108)

## The Composition Seam: One IR In, One Part Body Out

`ArchetypeComposer` is a `const` class with a single method, `compose(PolymorphicIr, {Set<String>? onlyNodeQualNames})`, returning a **directive-free part-file body**. An empty `roots` list returns the empty string so the caller can append unconditionally; otherwise the composer builds a `List<String>` of independently formatted fragments and joins them with a blank line. Nothing in the returned text imports, exports or declares `part of` — the owning library already imports `package:zorphy_annotation/zorphy_annotation.dart` for the archetype annotations themselves, and the builder prepends the `part of` header.

The diagram below traces one build step from the analyzer element to the written asset. Read it left to right: resolution is shared and cached, composition is per-library and local-only, and the output extension is chosen from the library's own parsed `part` directives.

```mermaid
flowchart LR
  A["BuildStep input .dart"] --> B["resolver.libraryFor allowSyntaxErrors"]
  B --> C["_samePackageClosure"]
  C --> D["resolveWithCache -> HierarchyResolver"]
  D --> E["PolymorphicIr nodes + roots"]
  E --> F{"ir.hasErrors?"}
  F -- yes --> G["InvalidGenerationSourceError"]
  F -- no --> H["re-root at input-local nodes"]
  H --> I["ArchetypeComposer.compose localIr + onlyNodeQualNames"]
  I --> J["fragments joined by blank line"]
  J --> K["part of header + ignore_for_file"]
  K --> L["changeExtension .zorphy.dart or .g.dart"]
```

Two properties of this seam matter for anyone extending it. First, composition is **string-level over spec-level emitters**: each emitter formats its own fragment through its own `ZorphyEmitter` (a `code_builder` `DartEmitter` plus a reused `DartFormatter` at page width 80), and the composer concatenates the already-formatted results — the library as a whole is never re-formatted. Second, emission is **library-local**: the builder walks every root's subtree, keeps only the nodes whose `qualifiedName` starts with the input library's URI prefix, and re-roots at the topmost kept node, while the full graph stays in `nodes` so field merges and `extends` edges still resolve against a cross-library base.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L82-L106), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L434-L435), [emitter.dart](zorphy/lib/src/emission/emitter.dart#L9-L57), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L63-L108), [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L122-L143)

## Emitter Ownership: What Each Archetype Actually Receives

The composer's central design constraint is that the emitters own **disjoint class surfaces**. `PolymorphicClassEmitter` alone declares classes; every other surface is either spliced *into* those classes through the `extraMethods` / `extraFields` hooks or appended as a top-level declaration after the class that owns the reference. The table is the composition contract in full.

| Surface | Emitter | Placement | Gate |
| --- | --- | --- | --- |
| Sealed/final class shape, `fromTrusted`, value methods, `principalKey` | `PolymorphicClassEmitter` | declares the classes | every non-intent root; generic hierarchies included |
| `fromWire` / `toWire` / `fromJson` / `toJson` | `BoundaryCodecEmitter` | spliced via `extraMethods` | every node from `_walkCodec`; aliases yield to a user member of the same name |
| `<Root>Patch`, `<Intermediate>Patch`, `<Leaf>Patch` | `PolymorphicPatchEmitter` | top level, after the classes | entity and state roots with no type parameters |
| `<Name>MockData`, `<Name>WireFixtures` | `MockFixtureEmitter` | top level | every root, generics skipped by the emitter |
| `static const lenses` + `<Name>Lenses` | `LensEmitter` | field spliced, class top level | concrete, non-generic, non-intent, ≥1 writable field |
| `static resolvePath` | `JsonPointerEmitter` | spliced via `extraMethods` | every non-generic node, sealed roots included |
| `static const descriptor` + `_<Entity>Descriptor` | `EntityDescriptorGenerator` | field spliced, class top level | emittable entities |
| `<Name>Fields` + `ZorphyField` constants | `EntityFieldsGenerator` | top level | concrete, non-generic entity/value with payload |
| `when` / `maybeWhen` | `PolymorphicMatcherEmitter` | extension on the root | union roots, unconditionally |
| `changeTo<Sibling>` | `PolymorphicMorphingEmitter` | extension per concrete source | every non-intent hierarchy with a sibling pair |
| Intent classes, `intentName`, `intentDigest`, intent `fromWire` | `IntentEmitter` | declares its own classes | intent roots, exclusively |

The **intent** row is the one exception to "one class emitter": `IntentEmitter` declares its own class surface, so the composer's codec loop and class loop are both closed to intent roots — otherwise every intent class would be declared twice. Intents still contribute their *names* to the codec's `knownNodes`, so an intent-typed field on an entity decodes through `<Intent>.fromWire` instead of travelling as an unvalidated raw wire value. `@ZorphyUnion` has no `ArchetypeKind` of its own: it lowers to `value` and is distinguished by `ZorphyNodeIr.isUnion`, which is what makes the root implement `ZorphyUnionBase` rather than `ZorphyValueBase`.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L12-L57), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L113-L120), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L146-L149), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L605-L621), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L23-L38), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L404-L413)

## Traversal Discipline: Three Walks, Two Refusals

Which nodes exist, for emission purposes, is answered by three different walks with deliberately different fail-closed rules. Conflating them is the easiest way to emit an unbound type parameter or a non-exhaustive `switch`.

| Walk | Rule | Used by |
| --- | --- | --- |
| `_walk` | prunes a generic node **and its whole subtree** | `knownNodes`, pruned-field guard, codec helper selection, intent reachability |
| `_walkCodec` | keeps a generic **concrete leaf**, prunes a generic dispatch node with its subtree, and prunes any child failing `isEmittableChild` | codec methods, JSON aliases, `resolvePath`, lens registry, descriptor field |
| `PolymorphicClassEmitter.emittableLeaves` | depth-first concrete leaves, pruning a non-emittable child with its subtree | class emission, matcher arms, morphing endpoints, the `copyWith` collision guard |

`isEmittableChild(child, parent)` is the arity rule that makes generics work at all: a generic parent needs every type parameter bound in the child's `extends` clause, the IR carries no interface type arguments, so the child binds them positionally with its **own** parameters and the arities must match. `class SliceData<T> extends AsyncSlice<T>` is emittable; a non-generic leaf under a generic parent is not, and stays pruned with everything below it. The class emitter, the matcher and the composer all call the same predicate, which is why they can never disagree about what was emitted.

Because a pruned node has no `fromWire`, a field that *names* one would be classified as a scalar and written to the wire as a raw object — silently, since nothing fails to compile. The composer therefore raises `ArgumentError.value` before emitting anything, naming the offending `Node.field` and the pruned type. A second refusal guards the top-level `<Class>CopyWith` interface names against a model class of the same name in the same library, and it is deliberately scoped to the *emitted* leaf set so a library that generated before the guard still generates.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L124-L175), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L206-L238), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L611-L645), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L152-L165), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L264-L287), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L353-L363)

## Emission Order Inside One Library

Order is not cosmetic: a top-level `<Name>Lenses` class must follow the class whose spliced `lenses` field references it, and the codec's shared helpers must follow the hierarchies that call them. The composer fixes one deterministic order, which is what the golden tests pin byte-for-byte.

```mermaid
flowchart TD
  S["start compose"] --> T{"roots empty?"}
  T -- yes --> Z["return empty string"]
  T -- no --> U["precompute ownFields, payloads, knownNodes, topLevelIr"]
  U --> V["precompute resolvePaths, lensRegistries, descriptorFields, needsSentinel"]
  V --> W["for each non-intent root"]
  W --> W1["class fragment, sentinel only on first root"]
  W1 --> W2["patch fragment for entity or state"]
  W2 --> W3["mock fragment"]
  W3 --> X["codec helper subset, then lens classes, then Fields classes"]
  X --> Y["descriptor classes"]
  Y --> Y1["intent fragments, then intent mocks"]
  Y1 --> AA["matcher extensions for every root"]
  AA --> AB["morphing extensions for non-intent roots"]
  AB --> ZZ["join non-empty fragments"]
```

The precomputation phase is where most of the composer's complexity lives: `_ownFields` produces the per-node *own* field map the class emitter expects (it unions ancestors itself), `_payloads` produces the *full* nearest-first payload the codec expects, `topLevelIr` narrows `ir.nodes` to locally emitted nodes for the top-level surfaces, and `needsSentinel` scans every emitted leaf's payload for a nullable field. The per-root loop then assembles `extraMethods` and `extraFields` keyed by `className`, adding the JSON aliases (minus any name a user member occupies), the `resolvePath` resolver, the lens registry and the descriptor field.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L239-L276), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L277-L346), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L356-L416), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L418-L434), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L664-L706), [archetype_composer_golden_test.dart](zorphy/test/golden/archetype_composer_golden_test.dart#L1-L10)

## Library-Scoped Singletons and Name Collisions

Four declarations are legal only **once per library**, and the composer is the only place that knows how many hierarchies a library holds. Each is gated explicitly rather than left to chance.

| Declaration | Gate | Collision strategy |
| --- | --- | --- |
| `_ZorphyCopyWithSentinel` class + `_sentinel` constant | `includeSentinelDeclarations: firstRoot && needsSentinel` | emitted on the first non-intent root only, and only if some emitted leaf has a nullable field |
| Codec helpers (`_boundaryAs`, `_boundaryDescribe`, …) | emitted if `codecNodes.isNotEmpty` | `usedHelperSpecs` computes exactly the called subset, so no `unused_element` warnings |
| `<Name>Lenses` accessor classes | emitted if non-empty, inside the same guard | registry field name falls back `lenses` → `lensesView` → `$$lenses`, else no registry |
| `_<Entity>Descriptor` classes | emitted if non-empty | field name falls back `descriptor` → `entityDescriptor` → `$$descriptor`, else no descriptor |

Numeric widening is the subtle member of this group: an intent's `num` field decodes value-exact through `_boundaryAs<num>` while an entity's widens through `_boundaryDouble`, so the composer passes `noWidenClassNames` (every intent node in the library) into helper selection. Omitting it would produce a library whose only numeric field is an intent's and whose `_boundaryAs` was never emitted.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L250-L276), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L330-L335), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L347-L397), [boundary_codec_emitter.dart](zorphy/lib/src/emission/boundary_codec_emitter.dart#L462-L500), [lens_emitter.dart](zorphy/lib/src/emission/lens_emitter.dart#L41-L67), [entity_descriptor_generator.dart](zorphy/lib/src/emission/entity_descriptor_generator.dart#L124-L136), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1747-L1780)

## Patch Composition: Depth-First Over the Concrete Subtree

`_emitEntityPatches` is the composer's only recursive emitter call, and its shape is worth reading closely because the hierarchy's *abstract* nodes are first-class patch surfaces rather than aliases. A childless root is its own concrete leaf and emits a single `<Name>Patch implements ZorphyPatch<<Name>>`; a hierarchy emits `emitRoot` with the sealed root patch, the shared patch and one subtype patch per concrete leaf; an abstract intermediate emits `emitIntermediatePatch`, extending the nearest patch base, declaring its own fields, and receiving the leaf patches below it.

```mermaid
flowchart TD
  R["NotificationPatch sealed, implements ZorphyPatch of Notification"] --> RS["NotificationSharedPatch, apply dispatches on runtime type"]
  R --> I["OrderIntermediatePatch extends NotificationPatch"]
  I --> L1["OrderNotificationPatch extends OrderIntermediatePatch"]
  I --> L2["RefundNotificationPatch extends OrderIntermediatePatch"]
  R --> L3["PriceDropNotificationPatch extends NotificationPatch"]
```

Two details drive the field-type maps. The root's `subtypeFieldTypes` carries each leaf's **full inherited payload**, because the shared `apply` arm writes every field it maps including ones a leaf inherits without redeclaring; the intermediate's `leafFieldTypes` also carries the leaf's own payload, because the intermediate `apply` dispatches through each leaf's `copyWith` and a covariantly narrowed field must be cast to the leaf's declared type. `_payloadFields` keeps the nearest declaration of a name, so a narrowed inherited type wins. Note one documentation drift to be aware of when navigating: the composer's library-level comment and the `_emitEntityPatches` doc comment still describe a `typedef <Intermediate>Patch = <Root>Patch` alias, while the implementation and `PolymorphicPatchEmitter.emitIntermediatePatch` both emit a real intermediate class — the inline walk comment and the emitter doc reflect current behaviour.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L437-L562), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L564-L609), [polymorphic_patch_emitter.dart](zorphy/lib/src/emission/polymorphic_patch_emitter.dart#L167-L203), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L31-L39)

## Type Lowering and the code_builder Boundary

Every emitter crosses the same `code_builder` boundary, and two helpers exist purely to make that boundary lossless. `referType` works around a code_builder 4.x defect where `TypeReference.isNullable` is dropped for field, parameter and return types: a nullable type — including a nullable generic like `List<int>?` — is stored whole in `symbol` with an empty `types` list so it is emitted verbatim. `_lowerType` strips the synthesized v3 `$` / `$$` declaration prefixes, and `_superTypeName` binds a generic parent with the child's own bare parameter names. `ZorphyEmitter` owns the single formatting path: `emitSpecs` wraps a `List<Spec>` in a `Library` (merging directives if a `Library` is already present), and a `FormatterException` falls back to raw output unless `strict` is set.

Sources: [type_ref.dart](zorphy/lib/src/ast/type_ref.dart#L9-L60), [polymorphic_class_emitter.dart](zorphy/lib/src/emission/polymorphic_class_emitter.dart#L1725-L1745), [emitter.dart](zorphy/lib/src/emission/emitter.dart#L41-L96)

## Extending the Composed Surface

The composer is a closed list of emitter calls, not a registry — adding a surface today means adding a precomputed map plus a fragment append in `compose`. The **typed plugin system** is the sanctioned extension seam for consumers who need extra members without forking the composer, and it plugs in at the same `Spec` level the composer splices through `extraMethods` / `extraFields`; see [Extensible Emission via the Typed Plugin System](21-extensible-emission-via-the-typed-plugin-system). The wire vocabulary itself is centralized in `WireKind`, whose `matrixKey` values are the drift gate's contract: a new classifier branch in any wire emitter must add a `WireKind` and a matrix row or the completeness gate fails.

Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L277-L323), [wire_kind.dart](zorphy/lib/src/emission/wire_kind.dart#L1-L33), [plugin/zorphy_plugin.dart](zorphy/lib/src/plugin/zorphy_plugin.dart#L1-L40)

## Where to Go Next

The class shape the composer splices into — `fromTrusted`, the sentinel-based `copyWith`, the `<Class>CopyWith` carrier pair from issue #432 — is documented in [Immutable Class Shapes, CopyWith, and Sentinel Defaults](11-immutable-class-shapes-copywith-and-sentinel-defaults). The patch algebra the composed `<Name>Patch` classes implement is in [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync), the wire surface in [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult), the union surfaces in [Sealed Unions, Pattern Matching, and Sibling Morphing](14-sealed-unions-pattern-matching-and-sibling-morphing), and the intent surface in [Replay-Safe Intents and Canonical Intent Digests](15-replay-safe-intents-and-canonical-intent-digests). For the reflection-free registries the composer splices, read [Reflection-Free Entity Descriptors and Type-Safe Field Selectors](16-reflection-free-entity-descriptors-and-type-safe-field-selectors) and [Typed Lenses and JSON Pointer Path Resolution](17-typed-lenses-and-json-pointer-path-resolution); for the seed builders, [Mock Data Seeding and Compile-Time Diagnostic Gates](18-mock-data-seeding-and-compile-time-diagnostic-gates). The golden tests that pin this composition are covered in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).