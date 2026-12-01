# Test List — 466: hierarchy_resolver.dart mutation coverage

Scope: `zorphy/lib/src/parser/hierarchy_resolver.dart` only. Evaluated
(analyzer-backed) runtime tests; no production behavior change is intended —
survivor-driven edits, if any, must be equivalent-code simplifications.

## Suite: `test/runtime/hierarchy_resolver_evaluated_test.dart`

| Group | Behavior pinned |
|---|---|
| entry points | empty-IR identity for annotation-free libraries; `resolveClass` delegates to its library; `resolveLibraries` merges a cross-library subtype; `parsedLibraries` map is consulted instead of re-parsing (populated and deliberately-empty variants) |
| graph wiring | three-level tree: nearest-ancestor parent, `isSealedRoot`/`isAbstractIntermediate`/`isConcreteLeaf` partition, `root` stamping per Phase 3b (every node carries its hierarchy ROOT, not its immediate parent), resolved-ancestor `superTypes`, transitive `allConcreteLeaves`; qualified-name node keys with two same-named classes in two libraries; unannotated intermediate skipped by the nearest-annotated walk |
| inherited resolution | root discriminator wins over a subtype's own; entity `principalKey` inheritance; intent `replaySafe` inheritance; non-entity archetypes carry no principal key/replay safety |
| declared fields | getter+field declaration order, statics skipped, nullability split from type text, `@ZorphyDomainBool()` on getter and on field form, enum values + collection/nested/Map element enum names, constructor defaults incl. first-wins across constructors, generic type-parameter text |
| diagnostics | E002 mixed-archetype per node with archetype labels; E001 missing/unusable principal key (none, absent field, nullable, wrong type) and the clean int-key case; E003 discriminator collision incl. same-name re-entry; E004 non-canonical intent payloads incl. inherited payload dedup; E005 discriminator collision; canonical allowlist produces no E004 |
| unions | redirecting factories lower to synthetic leaves; root-only `variantFactories`/`userMembers`; `variantsWithoutFromTrusted`; own-root `implements` is not a conflict; different-root `implements` reports the dropped union edge; non-union classes ignore factory targets |
| wire naming | snake-case discriminator values; `snakeCaseName` delegation |

## Fixture consolidation

Seven analyzer-backed fixture libraries (`tree`, `fields`, `mix`, `intent`,
`union`, plus small inline two-file ones) replace ~20 single-purpose ones so
every mutant re-runs only ~7 library resolutions. Two behaviors are pinned
rather than worked around:

- E001 runs only for `archetype == entity && superTypes.isEmpty`, so
  key-less state/intent/value roots stay silent and an entity subtype whose
  inherited key is not locally declared (`$NamedAccount`) reports nothing —
  the `||` mutant in that condition is killed by the clean-graph
  `diagnostics isEmpty` assertion plus the four entity-root E001 cases;
- a redirected union factory target whose nearest annotated supertype is a
  different root keeps that parent and yields the e002 "union edge is
  dropped" diagnostic keyed on the union root (`$Stray`).
