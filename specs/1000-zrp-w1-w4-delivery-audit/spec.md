# 1000 — ZRP W1–W4 delivery audit: verification pass

Status: implemented (verification pass + the two audit tests)
Audited at: `master` `e83c4b6b` (zorphy 3.3.9)
Issue: https://github.com/arrrrny/zorphy/issues/1000
Part of: #847 (closed epic)

The four wave issues (#843–#846) were closed with none of their acceptance
boxes ticked. This document is the audit the issue asks for: every acceptance
item checked against the tree, with the command that proved it or the issue
that owns it. Rows are grouped per wave, and the two tests the acceptance
names are now committed:

- `zorphy/test/emission/composite_key_mock_seed_test.dart` — the composite-key
  mock seeder row.
- `zorphy_annotation/test/zorphy_field_test.dart` → group
  `issue #1000 — field-kind × filter × sort contract` — the kind × filter ×
  sort contract.

Owning issues for the undelivered items: #996 (`@ZorphyIndex`), #997 (typed
composite key / `Fields.key`), #999 (docs: skill sections + CHANGELOG),
`arrrrny/zuraffa_core#236` (kernel `watchQuery` consults an index).

## Verification commands (run on this tree)

```bash
# W1
cd zorphy && dart test -j 2 test/emission/composite_principal_key_test.dart
cd zorphy && dart test -j 2 test/validate_test.dart \
  test/runtime/archetype_parser_evaluated_test.dart \
  test/runtime/entity_config_test.dart \
  test/runtime/hierarchy_resolver_evaluated_test.dart \
  test/runtime/principal_key_components_evaluated_test.dart \
  test/emission/entity_descriptor_test.dart \
  test/runtime/entity_descriptor_generator_test.dart \
  test/runtime/entity_descriptor_evaluated_test.dart
cd zorphy && dart test -j 2 test/emission/composite_key_mock_seed_test.dart
# W2
cd zorphy && dart test -j 2 test/emission/intent_descriptor_test.dart
cd zorphy && dart test -j 2 test/release/intent_identity_runtime_type_test.dart
# W3
cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart
# W4
cd zorphy && dart test -j 2 test/runtime/collection_element_delta_test.dart \
  test/emission/patch_three_way_merge_test.dart \
  test/runtime/list_patch_op_survivors_test.dart
# shared
cd zorphy && dart test -j 2 test/release/wire_capability_matrix_test.dart
cd zorphy && dart test -j 2 test/api/api_summary_golden_test.dart
```

Result: every command above exits 0 (`All tests passed!`). The counts are in
the PR body.

## W1 — composite principal keys (#843)

| Acceptance item | Status | Evidence |
| --- | --- | --- |
| CLI emits `encodeKey` / `validateKey` / `keyDigest` / `principalKeyFields` | Delivered | `composite_principal_key_test.dart` (AOT) passes |
| `validateKey` on a null component → `BoundaryErr('/sellerId')` | Delivered | same test (AOT probe) passes |
| `keyDigest` stable across isolates, no `hashCode` | Delivered | same test passes |
| Patch wire carries the composite key map, round-trips | Delivered | same test (`patch.toEnvelope(principalKey: keyMap)`) passes |
| … wire matrix rows added | Not applicable | the matrix enumerates FIELD KINDS, not key shapes; the composite surface is pinned by the AOT probe + api golden instead |
| Mock seeder never emits a null key component | Delivered | **new** `composite_key_mock_seed_test.dart`: seeded key is `validateOk`, no null component, deterministic, distinct per seed |
| `zorphy validate` flags the concatenated-string anti-pattern | Delivered | `validate_test.dart` (ZORPHY_E006) passes |
| Downstream kernel tests, api golden, mutation gate | api golden Delivered; kernel is `zuraffa_core#150` (closed, other repo); mutation gate deferred to the merge gate | `api_summary_golden_test.dart` passes |

## W2 — intent descriptor (#844)

| Acceptance item | Status | Evidence |
| --- | --- | --- |
| `static const descriptor` with `replaySafe` / `intentName` | Delivered | `intent_descriptor_test.dart` passes |
| Wire matrix: intent × both `fromWire` shapes agree; unknown discriminator → `BoundaryErr` | Delivered | `wire_capability_matrix_test.dart` (`intent descriptor honors the matrix (#844)`) passes; `intent_descriptor_test.dart` A5 |
| No `runtimeType.toString()` on identity paths | Delivered | `intent_identity_runtime_type_test.dart` passes |
| Api golden | Delivered | `api_summary_golden_test.dart` passes |
| Fixture with replay-safe and non-replay-safe intents | Delivered | `intent_descriptor_test.dart` (`the shared example fixture covers both replay decisions`) passes |
| Mutation gate | Deferred to the merge gate | a local sweep of the manifest costs over an hour on this host (see #845's test list); the merge task owns the full gate |

## W3 — filter/sort family and indexes (#845)

| Acceptance item | Status | Evidence |
| --- | --- | --- |
| Every filter and sort per scalar field kind, contract-tested | Delivered | **new** contract group in `zorphy_field_test.dart` (8 kinds × full surface); the whole file passes (53 tests) |
| `Fields.key.equals(...)` on a composite key; a partial key is a compile error | Not delivered | owned by #997 |
| `@ZorphyIndex` emits a const; `watchQuery` consults it | Not delivered | owned by #996 + `zuraffa_core#236` |
| `zorphy validate` warns on a queried entity with no index | Not delivered | owned by #996 |
| Api golden | Delivered | `api_summary_golden_test.dart` passes |
| Mutation gate | Deferred to the merge gate | same reason as W2 |
| Skill "Query fields" section | Not delivered | owned by #999 |

## W4 — patch ergonomics (#846)

| Acceptance item | Status | Evidence |
| --- | --- | --- |
| `isEmpty` / `changedPaths` / `applyIfPresent` public; `diff(a, a).isEmpty` | Delivered | `collection_element_delta_test.dart` passes |
| One element operation for one changed price in a keyed list of 200 | Delivered | same file (`One changed element of 200 encodes exactly one op`) passes |
| Three-way merge of two element-level deltas composes; matrix row | Delivered | same file (`two deltas on different elements compose with no conflict` / `the same element conflicts`) passes |
| Wire matrix rows | Delivered | `wire_capability_matrix_test.dart` passes (collection-enum rows) |
| Api golden | Delivered | `api_summary_golden_test.dart` passes |
| Mutation gate | Deferred to the merge gate | same reason as W2 |
| Skill documents the collection-delta rule | Not delivered | owned by #999 |

## Acceptance

- [x] Every row above reads Delivered with a command, or links the issue that
  owns it (or names why the row is not applicable).
- [x] #843, #844, #845 and #846 each carry a closing comment naming this audit.
- [x] A composite-key mock test and a field-kind × filter × sort contract test
  exist (`composite_key_mock_seed_test.dart`,
  `zorphy_field_test.dart` contract group).
