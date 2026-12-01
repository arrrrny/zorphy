Zorphy emits two things that most code generators leave to the consumer: **trusted seed data** for every node in a hierarchy, and **generation-blocking diagnostics** that refuse to emit source which would compile but misbehave at runtime. The first half is `MockFixtureEmitter`, which produces a `<Name>MockData` builder namespace and a `<Name>WireFixtures` boundary-fuzzing class per node, unconditionally — no preset, no `generate*` toggle. The second half is the `ZorphyDiagnostic` channel: five error codes plus one lint, raised during hierarchy resolution and turned into an `InvalidGenerationSourceError` by the shared-part builder before any file reaches disk. This page explains how the seeder stays deterministic and type-honest, how the fixture classes drive a 100%-`BoundaryErr` corruption gate, and how the diagnostic pipeline fails a real `build_runner` run.

Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L1-L111), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L40-L113)

## Two Halves of One Fail-Closed Posture

Both mechanisms answer the same question — *can this declaration be lowered honestly?* — at different moments. The seeder answers it at **emission** time by refusing to fabricate a value; the diagnostic channel answers it at **resolution** time by refusing to emit at all. Neither ever produces source that compiles and then throws for a reason the generator already knew.

```mermaid
flowchart TD
    A["Annotated library + same-package closure"] --> B["HierarchyResolver.resolveLibrary"]
    B --> C["Phase 4 / 4b / 4c diagnostics"]
    C --> D{"ir.hasErrors"}
    D -- yes --> E["InvalidGenerationSourceError<br/>ZORPHY_E001..E005 + LINT"]
    D -- no --> F["ArchetypeComposer.compose"]
    F --> G["MockFixtureEmitter.emit(root)"]
    G --> H{"field type seedable?"}
    H -- "nullable" --> I["omit argument"]
    H -- "non-nullable" --> J["throw UnsupportedError"]
    H -- yes --> K["seeded literal"]
    G --> L["WireFixtures.validMap / corruptMaps"]
```

The composer calls the seeder twice: once in the per-root loop for non-intent hierarchies and once for each intent root, so an `@ZorphyIntent` gets the same mock-first surface as an entity. Both call sites are gated on `root.typeParameters.isEmpty`, matching the generator's own posture toward generic hierarchies. Sources: [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L336-L345), [archetype_composer.dart](zorphy/lib/src/emission/archetype_composer.dart#L407-L416)

## The `<Name>MockData` Surface

Each emitted class is a namespace of static builders with a private constructor — uninstantiable without an analyzer-visible `abstract` on a class that only holds statics. Three members are emitted where they apply: `single({int seed = 0})`, `list({int count = 10})`, and `samplePatch()` for `@ZorphyEntity` nodes only. `single` constructs through the node's own `fromTrusted`, except for intents, which carry no `fromTrusted` and are constructed through their plain named-parameter constructor. A fieldless leaf uses the `const` form for every archetype except intent, whose constructor is not `const`. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L194-L235), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L284-L330)

A node with concrete leaves becomes a **dispatch** node: `single` is a `switch (seed % leaves.length)` over `<Leaf>MockData.single(seed: seed)`, in depth-first pre-order, so `list(count: n)` walks every registered subtype and each element's principal key is unique. The root's return type stays the sealed root, which is what makes a heterogeneous `List<Notification>` legal. `samplePatch()` on a dispatch node delegates to `leaves.first` rather than instantiating its own patch, because a sealed root patch is implicitly abstract while its concrete subtype patches extend it. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L262-L272), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L396-L399)

## The Determinism Contract

Every seed value is a pure function of `(seed, field name, field type)`. Nothing reads a clock or `Random`, and the per-field offset is derived from the field **name** via a `sum * 31 + codeUnit` fold rather than `Object.hashCode`, which is not stable across processes and would make a golden fixture churn. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L54-L65), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L945-L955)

| Declared type | Seed expression | Notes |
| --- | --- | --- |
| `String` | `'<slug>-${seed}'` | interpolated, since `String + int` does not type-check |
| `int` / `num` | `seed % 97 + offset(name)` | offset keeps two same-typed fields apart |
| `double` | `(seed % 97 + offset).toDouble() + 0.5` | |
| `bool` | `(seed + offset) % 2 == 0` | |
| `DateTime` | `DateTime.utc(2026,1,1).add(Duration(hours: …))` | |
| `Duration` | `Duration(hours: seed + offset)` | |
| `enum` | `EnumType.values[seed % EnumType.values.length]` | cycles every member across `list(count:)` |
| `List<T>` / `Set<T>` | one seeded element, else **empty** | empty is a valid value, so the variant stays in rotation |
| `Map<K,V>` | one entry, key seeded at its own declared type | unseedable key or value ⇒ empty map |
| nested `$Entity`, `Uint8List`, `Uri`, type var | `null` | no honest literal exists |

The `null` row is the important one: the seeder is **total over its surface and `null` everywhere else**. An earlier catch-all handed every unrecognized type a `String`, and the emitted source then failed to compile at the call site. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L586-L630), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L645-L689)

## `@ZorphyMock` Hints and the Fit Check

`@ZorphyMock` annotates a **field**, not a class — the one annotation in the package that does. It carries `preset` (one of the reserved `ZorphyMockPresets`: `email`, `uuid`, `price`, `url`) and/or `example`, a literal used verbatim. Because the IR deliberately carries no annotation data, the producer reads the hints off its own class elements and passes them into `emit` as a field-name → hint map. Sources: [archetypes.dart](zorphy_annotation/lib/src/archetypes.dart#L136-L177), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L67-L80)

Precedence is `example` → reserved `preset` → type default, and every hint must **fit the declared type** before it is used. A `price` preset on an `int` field, an `email` on a `bool`, or a `null` example on a non-nullable field all fall through to the type default rather than emitting a literal the constructor parameter would reject. An unrecognized preset name is treated as a consumer-defined seed the generator cannot know, so it also falls through — the generator does not "correct" a near-miss name. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L424-L478), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L480-L531)

The fit check recurses into collections, checking collection **kind** before elements (an empty `List` cannot seed a `Set` field) and stripping only the outer `?` so inner element nullability survives. Collection literals recurse element-wise too, so `example: [[]]` on a `List<List<Status>>` stays nested and a `Map<int,int>` example keeps its int key instead of being stringified. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L537-L561), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L493-L522)

## Seedability: Never Fabricate

When a field's type is outside the seeder's surface, the callers decide the outcome rather than the seeder inventing a value:

| Situation | Emitted behaviour |
| --- | --- |
| nullable unseedable field | omitted from the `fromTrusted` argument map; stays `null` |
| non-nullable unseedable field | `single()` body becomes `throw UnsupportedError('<Node>MockData has no seedable value: …')` |
| `samplePatch()` | field skipped either way — its fluent builder carries more than a raw value |
| node with type parameters | nothing emitted at all, and the walk skips everything below it |
| node with no emittable concrete subtype | `UnsupportedError` naming the reason |

A throw beats a call that does not compile, and it keeps the rest of the class usable: `list()` and `samplePatch()` still resolve. The generic skip mirrors `PatchGenerator.shouldGenerate` withholding a generic sealed root, and the leaf filter (`if (leaf.typeParameters.isEmpty)`) exists so a root's rotation arms never name a `MockData` class that was not emitted. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L82-L103), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L274-L282), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L332-L342)

`samplePatch()` builds through the field's own `with<Name>` fluent builder, and `hasFluentBuilder` tests the **resolved** type for a `$` anywhere inside it — so `List<$CategoryNode>` and `Map<String, $Tag>` are rejected, where a `startsWith(r'$')` gate would have let them through to a seed the field rejects. `$` is not legal in an ordinary Dart identifier, so no wrapper-stripping grammar is needed and no false positive is possible. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L370-L381), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L728-L752)

## `<Name>WireFixtures`: The Corruption Gate

`@ZorphyEntity` and `@ZorphyIntent` nodes additionally receive a `<Name>WireFixtures` class with two members. `validMap({int seed = 0})` is simply `<Name>MockData.single(seed: seed).toWire()`. `corruptMaps()` returns one systematically corrupted payload per required field, plus discriminator cases where the decoder actually reads the tag. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L808-L845), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L10-L11)

Two subtleties make the acceptance criterion — **100% of `corruptMaps()` decode to `BoundaryErr`** — actually hold. First, the missing/unknown-discriminator maps are emitted only when `!node.isConcreteLeaf`, mirroring the boundary codec's own `_dispatchFromWireBody` vs `_leafFromWireBody` split; a concrete leaf's `fromWire` never reads the tag, so those maps would decode successfully. Second, `_corruptValueForType` returns `null` for `Object`/`dynamic`, because `_boundaryAs<Object>` accepts `12345` and a fabricated numeric "corruption" would return `BoundaryOk`. The missing-key map still covers those required fields. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L859-L879), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L919-L943)

For a dispatch root, corruption iterates **every** emittable leaf at a distinct base index (`validMap(seed: i)`), not just `leaves.first`, so a consumer driving a boundary gate from the root class alone gets one corrupted payload per required field across the whole hierarchy. Sources: [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L881-L899)

## The Diagnostic Model

A `ZorphyDiagnostic` is a `(code, nodeName, message)` triple with a stable wire code and a `render()` of the form `ZORPHY_E001: $Product — message`. `isError` is `true` for every code today; the getter exists so a future advisory code does not have to change every caller. Sources: [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L75-L113)

| Code | Raised by | Meaning |
| --- | --- | --- |
| `ZORPHY_E001` | resolver, phase 3a | entity root missing `principalKey`, or the named field is absent / nullable / not `String` or `int` |
| `ZORPHY_E002` | phases 1, 3a | subtype mixes incompatible archetypes, or a union variant also implements a different root and loses its union edge |
| `ZORPHY_E003` | phase 4 | two nodes in one hierarchy share a `discriminatorValue` |
| `ZORPHY_E004` | phase 4b | intent field type has no canonical JSON form, so `toWire`/`intentDigest` could only throw at call time |
| `ZORPHY_E005` | phase 4b | intent field named after the hierarchy's `discriminatorKey`; the wire tag would be lost |
| `ZORPHY_LINT_NO_BOOL_FLAGS` | phase 4c | behavioral or lifecycle `bool` on a state / intent / union member |

Phase 4b exists because an intent payload is replayed across a trust boundary. The canonical-form check is a deliberately conservative allowlist — `bool`, `int`, `double`, `num`, `String`, `Object`/`dynamic`, `Map`, `Map<String, Object?>`, `List`, `Iterable` — so `DateTime` and custom classes are rejected at generation rather than trusted. The payload walk is nearest-declaration-first, exactly the walk `IntentEmitter` performs, so the check sees the same fields the emitted method will reference. Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L826-L881), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L883-L905)

## Enforcement on the Real Build Path

Diagnostics are inert data until something throws. `_ZorphySharedPartBuilder.build` resolves the library's IR through `resolveWithCache` and, on `ir.hasErrors`, throws `InvalidGenerationSourceError` with every rendered diagnostic joined by newlines — so a flagged declaration fails the actual `build_runner` run, not a side-channel check. The same builder is what emits the colocated `.zorphy.dart` / `.g.dart` part, which means the gate and the output share one code path by construction. Sources: [shared_part_builder.dart](zorphy/lib/src/shared_part_builder.dart#L38-L62)

```mermaid
flowchart LR
    subgraph Resolution
      R1["Phase 1 edges"] --> R2["Phase 2 wiring"]
      R2 --> R3["Phase 3 inheritance + E001/E002"]
      R3 --> R4["Phase 4 E003"]
      R4 --> R5["Phase 4b E004/E005"]
      R5 --> R6["Phase 4c NO_BOOL_FLAGS"]
    end
    R6 --> IR["PolymorphicIr.diagnostics"]
    IR --> B["shared_part_builder"]
    B -->|hasErrors| X["InvalidGenerationSourceError"]
    B -->|clean| C["ArchetypeComposer + MockFixtureEmitter"]
```

Sources: [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L227-L255), [hierarchy_resolver.dart](zorphy/lib/src/parser/hierarchy_resolver.dart#L594-L637)

## `ZORPHY_LINT_NO_BOOL_FLAGS` in Detail

The rule is name-based and archetype-scoped. `lifecycleFlags` (`isLoading`, `isFetching`, `isCreating`, `isUpdating`, `isDeleting`, `hasError`, `isError`) match exactly; `behavioralFlags` (`isRetry`, `silent`, `noCache`) match exactly; `force`, `skip`, `bypass` match by **prefix**, so `forceRefresh` and `forceReload` are both caught while `reinforced` is not. A non-`bool` field is never a match, so `String get isLoading` is allowed. Sources: [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L59-L90), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L39-L42)

Scope follows the archetype: `@ZorphyState` and `@ZorphyIntent` nodes are checked everywhere in their hierarchies; `@ZorphyEntity` / `@ZorphyValue` hierarchies are exempt by construction, since a boolean there is a domain fact and demanding an annotation for `inStock` would make the escape hatch the rule. A `@ZorphyUnion` hierarchy **is** checked even though the union lowers to `ArchetypeKind.value`, and a member reaches that scope two ways: a factory target carries `isUnion` itself, while a class that only `implements` the root keeps `isUnion = false` and is found through its `superTypes` chain. The graph walk dedupes on `qualifiedName`, not `className`, so two libraries declaring same-named classes are not collapsed into one unexamined node. Sources: [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L163-L199), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L98-L141)

The escape hatch is `@ZorphyDomainBool()`, applied to either an abstract getter or a real field. The parser is the one place that touches annotation objects, via a `TypeChecker` on the annotation URL; the lint consumes the lowered `ZorphyFieldIr.isDomainBool` flag and never sees an element, so the hatch changes no emitted code. `NoBoolFlagsLint.enforce` remains available for a caller that wants the lint alone, throwing `InvalidGenerationSourceError` with a `todo` naming the replacement; the production path does not call it, because phase 4c already routes the same hits into `ir.diagnostics`. Sources: [archetype_parser.dart](zorphy/lib/src/parser/archetype_parser.dart#L88-L95), [polymorphic_ir.dart](zorphy/lib/src/parser/polymorphic_ir.dart#L140-L149), [no_bool_flags_lint.dart](zorphy/lib/src/lints/no_bool_flags_lint.dart#L143-L161)

## How Each Guarantee Is Proven

The two halves are verified by different test layers, and the layering is deliberate: a `contains(...)` assertion cannot see an `argument_type_not_assignable`, and a hand-written `expect(true, isTrue)` cannot prove the absence of a toggle.

| Guarantee | Layer | Mechanism |
| --- | --- | --- |
| emitted shape (`single`/`list`/`samplePatch`, rotation, no toggle) | golden | string/regex assertions over real emitter output |
| emitted source **compiles** | compile probe | splices emitter output into a throwaway package inside the checkout and runs `dart analyze` |
| `uuidSeed` canonical shape | compile probe | 8-4-4-4-12 regex over slug × seed matrix, plus stability |
| 100% `corruptMaps()` → `BoundaryErr` with `FieldViolation.path` | runtime fuzz | decodes every corrupt map through the generated `fromWire` |
| no emitter/matrix drift | release gate | derives expected `WireKind` set from `MockFixtureEmitter.classifiedKinds` and friends |
| zero `generate*` toggle on archetypes | release gate | reads archetype source through the analyzer element model |

The compile probe is the answer to a specific historical defect: a node carrying a nested `$Entity`, an enum, a `List<$X>` or a `Map<String, $X>` was seeded as though every type were `String`, and the class only failed once somebody compiled it. The probe package lives inside the checkout so `dart pub get` resolves against the local `zorphy_annotation` rather than a published version the emitter was not built against. Sources: [mock_data_compile_test.dart](zorphy/test/golden/mock_data_compile_test.dart#L1-L15), [mock_data_compile_test.dart](zorphy/test/golden/mock_data_compile_test.dart#L53-L80), [mock_data_golden_test.dart](zorphy/test/golden/mock_data_golden_test.dart#L179-L186)

The drift gate closes a gap no per-emitter test can: `seedClassifiedKinds` is the single source of truth for what the seeder classifies, and the matrix test fails when a kind is classified by an emitter but has no matrix row, or a row names a kind no emitter classifies. `MockFixtureEmitter.classifiedKinds` exposes that set precisely so the gate derives its expectation instead of duplicating a literal. Sources: [wire_kind.dart](zorphy/lib/src/emission/wire_kind.dart#L94-L118), [mock_fixture_emitter.dart](zorphy/lib/src/emitters/mock_fixture_emitter.dart#L123-L127), [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L500-L554)

## Where to Go Next

The seeder and the diagnostic gate sit on top of surfaces documented elsewhere. For the wire format that `validMap`/`corruptMaps` target, read [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult). For the patch algebra that `samplePatch()` builds through, read [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync). For how the composer sequences these fragments with the class, codec, lens and descriptor surfaces, read [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition), and for the resolution phases that raise E001–E005, read [The Polymorphic Intermediate Representation and Hierarchy Resolution](8-the-polymorphic-intermediate-representation-and-hierarchy-resolution). The test layers summarized above are expanded in [Testing Strategy: Golden Tests, Mutation Gates, and Wire Capability Matrix](25-testing-strategy-golden-tests-mutation-gates-and-wire-capability-matrix).