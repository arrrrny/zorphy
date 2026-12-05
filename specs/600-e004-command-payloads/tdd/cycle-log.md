# TDD Cycle Log — 600: `ZORPHY_E004` accepts command payloads, fail-closed on raw entities

Scope: `zorphy/lib/src/parser/hierarchy_resolver.dart`,
`zorphy/lib/src/parser/polymorphic_ir.dart`,
`zorphy/lib/src/emission/archetype_composer.dart`,
`zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/lib/src/emission/wire_kind.dart`,
`zorphy/lib/src/emitters/intent_emitter.dart`.

`ZORPHY_E004` rejected every `@ZorphyIntent` field type it did not recognise as
canonical JSON, which made the natural CRUD command payloads
(`ZorphyPatch<Product>` for a partial aggregate mutation, a `@ZorphyValue`
command DTO) unwritable, while a raw `@ZorphyEntity` — the thing the rule exists
to forbid — produced the same generic message with no fix line.

Two behaviors, so two cycles: the type-aware allowlist in the parser, then the
wire round-trip that makes the newly-accepted payloads actually encode.

The distinction between an entity, a value and a patch exists only on the
analyzer `DartType`, so the resolver computes it once at field-build time and
carries it on `ZorphyFieldIr.hasCanonicalCommandForm` / `isEntityTyped`.

## Cycle 1 — RED: `ZorphyPatch<T>` and `@ZorphyValue` payloads are rejected

The new resolver tests in `test/runtime/hierarchy_resolver_evaluated_test.dart`
encode the allowlist and the fail-closed contract. Run against the base
(unfixed) `hierarchy_resolver.dart`, all three fail — `ZorphyPatch<Product>` and
the `@ZorphyValue` DTO are still reported as non-canonical, and the raw-entity
case still emits the old message with no fix line.

**RED evidence (command run, output excerpted):**

```bash
dart test test/runtime/hierarchy_resolver_evaluated_test.dart
```

  → `00:10 +35 -3: Some tests failed.` against the base (unfixed) resolver — the
allowlist is absent, so `ZorphyPatch`/`@ZorphyValue`/scalar payloads are all
rejected:

```text
00:08 +25 -1: diagnostics E004 rejects non-canonical intent field types [E]
  Expected: [
              'intent field "payload" has type "WeirdRef" with no canonical command wire envelope.\n'
                '  --> fix: replace `WeirdRef` with a `@ZorphyValue` command payload.'
            ]
    Actual: [
              'intent field "stamp" has type "DateTime" with no canonical JSON form; ...',
              'intent field "payload" has type "WeirdRef" with no canonical JSON form; ...'
            ]
00:09 +27 -2: diagnostics #600 accepts ZorphyPatch/@ZorphyValue/scalar command payloads [E]
  Expected: empty
    Actual: WhereIterable<ZorphyDiagnostic>:[...]
00:09 +27 -3: diagnostics #600 raw @ZorphyEntity intent field fails closed with the fix line [E]
  Expected: 'intent field "product" has entity type "Product" with no canonical command wire envelope.\n'
    Actual: 'intent field "product" has type "$Product" with no canonical JSON form; an intent field must be null, bool, num, String, ...'

00:10 +35 -3: Some tests failed.
```

## Cycle 1 — GREEN: the allowlist accepts commands, a raw entity still fails closed

After the type-aware allowlist, the same file passes: `ZorphyPatch<T>` over a
`@ZorphyEntity`, `@ZorphyValue` DTOs, scalars, enums, `DateTime`/`Duration`/`Uri`
and `List`/`Set`/`Map<String, V>` of those are accepted, while a raw
`@ZorphyEntity` (and any unknown class) still fails — now routed through
`ZORPHY_E004` with the `ZorphyPatch<T>` / `@ZorphyValue` fix line instead of the
generic JSON message.

## Cycle 2 — RED: the accepted patch payload does not compile in the composed program

`test/generation/intent_wire_boundary_test.dart` round-trips an intent carrying
`ZorphyPatch<Product>` and a `@ZorphyValue` field — it composes the real emitter
output and RUNS it. Against the emission side before this cycle, the composed
program does not compile: `IntentEmitter` resolves the field type through
`note.type`, which still carries the `$` archetype prefix, so the emitted
declaration names the type `$Product` instead of `Product`.

**RED evidence (command run, output excerpted):**

```bash
dart test test/generation/intent_wire_boundary_test.dart
```

  → `00:17 +10 -1: Some tests failed.` against the pre-cycle emitter — the
composed program is rejected by the Dart compiler, so no round-trip can run:

```text
00:17 +10 -1: #600 — ZorphyPatch/@ZorphyValue command payloads an intent carrying ZorphyPatch<Product> round-trips and replays [E]
  composed program failed (exit 254)
  --- stderr ---
  main.dart:784:21: Error: Type '$Product' not found.
    final ZorphyPatch<$Product> patch;
                        ^^^^^^^^
  main.dart:786:9: Error: Type '$CommandData' not found.
    final $CommandData data;
          ^^^^^^^^^^^^

00:17 +10 -1: Some tests failed.
```

## Cycle 2 — GREEN: `ZorphyPatch<T>` and `@ZorphyValue` round-trip through the codec

After `_dartType` strips the `$` prefix, `WireKind.patch` encodes via the patch's
own `toWire()` and decodes via the concrete `<T>Patch.fromWire`, and
`ArchetypeComposer` threads the library's `knownNodes` into `IntentEmitter` so a
`@ZorphyValue` field encodes/decodes as a nested node. The same command passes —
`roundTripOk=true`, `patchApplied=Gadget`, `dataNote=restock`, `digestSame=true`,
`outboxOk=true`, `outboxApplied=Gadget`:

**GREEN evidence:**

```bash
dart test test/runtime/hierarchy_resolver_evaluated_test.dart \
  test/generation/intent_wire_boundary_test.dart \
  test/release/wire_capability_matrix_test.dart
```

  → `00:18 +57: All tests passed!`

The new `WireKind.patch` row in `test/release/wire_capability_matrix_test.dart`
lands with the emitter that consumes it, per the wire-capability matrix rule. The
full suite, `dart analyze --fatal-infos` and the analyzer-14 leg are certified by
the merge gate.
