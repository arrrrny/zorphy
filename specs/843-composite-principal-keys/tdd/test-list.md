# TDD Test List — 843: composite principal keys

Feature: `@ZorphyEntity(principalKey: [#sellerId, #sku])` — an ORDERED
multi-field identity that the descriptor exposes as `principalKeyFields` /
`encodeKey` / `validateKey` / `keyDigest` / `keyComponent`, and that the scalar
`principalKeyField` / `principalKeyOf` pair no longer covers.

The RED evidence for every row below lives in `tdd/cycle-log.md` (eight cycles,
each a recorded failing command followed by the command that turned it green).

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | `zorphy create --principal-key sellerId,sku` emits the ORDERED symbol list; a component that is not declared is still declared by the scaffold; an empty key is rejected with "at least one principal key field" | `zorphy/test/cli/entity_creator_emission_test.dart` (`a COMPOSITE --principal-key emits the ordered symbol list`, `a missing composite component is still declared`, `an empty principal key is rejected`) | COMPLETE |
| 2 | The generated descriptor carries `principalKeyFields` / `encodeKey` / `validateKey` / `keyDigest` / `keyComponent` and NOT the scalar `principalKeyField` / `principalKeyOf` — and the emitted file compiles under AOT, where a textual assertion cannot see a `const` map literal over instance getters | `zorphy/test/emission/composite_principal_key_test.dart` (`encodeKey/validateKey/keyDigest behave under AOT`) | COMPLETE |
| 3 | A `null` component is a `BoundaryErr` naming `/sellerId`; a complete entity is a `BoundaryOk` | same file (AOT probe, `validateKey` branch) | COMPLETE |
| 4 | `keyDigest` is length-prefixed, name-bound and canonical with no `String.hashCode`: swapped components never share a digest, equal components in different instances do, and `null` is tagged distinctly from the text `'~null'` | same file (cycle 7 in the cycle-log) | COMPLETE |
| 5 | The patch envelope carries the composite key as a `Map<String, Object?>`, so `ZorphyPatchWire.principalKeyOf` returns a map rather than a scalar | same file (`patch.toEnvelope(principalKey: keyMap)`) | COMPLETE |
| 6 | A SCALAR identity keeps `ZorphySingleKeyDescriptor` and its scalar key form — the composite surface does not replace it | `zorphy/test/emission/entity_descriptor_test.dart`, `zorphy/test/runtime/entity_descriptor_generator_test.dart`, `zorphy/test/runtime/entity_descriptor_evaluated_test.dart` | COMPLETE |
| 7 | `zorphy validate` flags a multi-field identity modelled as one concatenated `String` (ZORPHY_E006) and does NOT flag a composite principalKey list | `zorphy/test/validate_test.dart` (`flags a multi-field identity concatenated into one String`, `a composite principalKey list is not flagged`) | COMPLETE |
| 8 | The parser lowers `#id` → `['id']` and `[#sellerId, #sku]` → the same ordered list, and the scalar projection of a composite identity is `null` on purpose | `zorphy/test/runtime/archetype_parser_evaluated_test.dart` (`COMPOSITE principalKey list` group) | COMPLETE |
| 9 | A repeated key component is rejected by `EntityConfig.principalKeyFields` (`ArgumentError`) and reported by the resolver as ZORPHY_E001 | `zorphy/test/runtime/entity_config_test.dart`, `zorphy/test/runtime/hierarchy_resolver_evaluated_test.dart` | COMPLETE |
| 10 | The annotation's normalization seam (`ZorphyEntity.principalKeyComponents`) answers the empty list for no key, `[#id]` for a symbol, the ordered list for a composite, an unmodifiable copy rather than the caller's list, and `ArgumentError` for any other shape | `zorphy/test/runtime/principal_key_components_evaluated_test.dart` | COMPLETE |
| 11 | The committed public-API golden reflects the new surface (`EntityConfig.principalKeyFields`) | `zorphy/test/api/api_summary_golden_test.dart` | COMPLETE |

## Driven by the change, not by the spec

| Behavior | Test |
|---|---|
| Every golden that instantiates `EntityConfig` still emits byte-identical output | `zorphy/test/golden/**`, `zorphy/test/emission/**`, `zorphy/test/generation/**` |
| The wire capability matrix still classifies each archetype | `zorphy/test/release/wire_capability_matrix_test.dart` |

## Not in this PR (named, not silently dropped)

- **Composite-key mock seeding.** The mock fixture emitter still seeds fields,
  not key components, so "a composite key is never null in mocks" is not
  asserted yet; it belongs with the seeder work in #847.
- **`zorphy migrate` rewriting `principalKey: #id` → `[#id]`.** Proposed design,
  not acceptance; it is v3 migrator scope (#825).
- **Mutation coverage of `entity_descriptor_generator.dart` and
  `polymorphic_class_emitter.dart`.** Both sit in the adapter `EXCLUDES` of
  `scripts/mutation_gate.sh`, so the composite behavior is pinned by the AOT
  probe rather than by a sweep over those two files.
- **`zuraffa_core`'s `ZfaStore` bucket-by-digest / outbox codec suite.** A
  downstream repo, not runnable from here; the descriptor surface it consumes is
  proven by the AOT probe, and the cross-repo verification is `zuraffa_core` A3.
