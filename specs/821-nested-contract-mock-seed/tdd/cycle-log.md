# TDD Cycle Log — 821: a nested `$`-declared contract field seeds by recursion

Scope: `_defaultSeedValue` in `zorphy/lib/src/emitters/mock_fixture_emitter.dart`
(the per-field seed classifier behind `<Name>MockData.single()`), the
`seedClassifiedKinds` set in `zorphy/lib/src/emission/wire_kind.dart`, and the
`nested entity` row of the wire-capability matrix
(`zorphy/test/release/wire_capability_matrix_test.dart`).

The behaviour under change is a capability, not a verdict: `<Name>MockData` and
`<Name>WireFixtures` had **no** seed for a field typed as another `$`-declared
contract, so an aggregate whose fields are contracts — the normal shape once a
wire is more than a flat record — could not be seeded at all.

## Reproduction (before any test)

The issue's verbatim reproducer, composed through the real pipeline
(`analyzer` → `HierarchyResolver` → `ArchetypeComposer`) and then RUN:

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy && dart run .dart_tool/repro821/probe.dart
```

```text
=== dart run exit=255 ===
Unhandled exception:
Unsupported operation: ProbeDocMockData has no seedable value: sellerKey is $SellerKey, which this emitter cannot seed
#0      ProbeDocMockData.single (…/program.dart:569:5)
```

`SellerKeyMockData.single(seed: 7)` — the leaf's own seeder, emitted by the same
emitter — works, which is what makes the gap a missing RECURSION rather than a
missing capability.

## Cycle 1 — RED

`zorphy/test/emission/issue_821_nested_contract_mock_seed_test.dart` composes
the issue's snippet and runs the composed library, because the defect is
invisible to a `contains(...)` assertion: the emitter happily emitted
`throw UnsupportedError(...)` and every fragment-shape assertion passed.

**RED evidence (commands run, outputs excerpted):**

```bash
cd zorphy && dart test test/emission/issue_821_nested_contract_mock_seed_test.dart -j 1
```

  → `00:05 +0 -1: a nested \`$\`-contract field seeds through its own MockData [E]: Some tests failed`:

```text
  Expected: <0>
    Actual: <255>
  the composed program failed:

  Unhandled exception:
  Unsupported operation: ProbeDocMockData has no seedable value: sellerKey is $SellerKey, which this emitter cannot seed
```

## Cycle 2 — GREEN

`_defaultSeedValue` now answers
`<Clean>MockData.single(seed: <seed>)` for a bare type carrying the `$`
declared-contract marker, before the scalar switch and before
`_structuredSeed` — so a bare field, a `List`/`Set` element and a `Map` value
all recurse, and the nested seed receives the CALLER's seed (the value stays a
pure function of it). A contract carrying a type argument (`$Box<int>`) stays
unseedable: a generic node is skipped by this emitter, so there is no
`BoxMockData` to call.

**GREEN evidence is the same command, run after the change:**

```bash
cd zorphy && dart test test/emission/issue_821_nested_contract_mock_seed_test.dart -j 1
```

  → `00:05 +1: All tests passed!`

## Cycle 3 — the recursion is BOUNDED (review round, PR #828)

Cycle 2's recursion had no base case, so it replaced a documented refusal with
a `StackOverflowError` on any CYCLIC `$`-contract graph — a shape
`hierarchy_resolver.dart:1075` explicitly supports — and it propagated a nested
node's own refusal to a carrier that used to omit the field. Both are measured
behaviour regressions against `origin/master`, not opinions.

**RED evidence — the pre-fix emitter (Cycle 2's), the new case against it:**

```bash
cd zorphy && dart test -j 1 test/emission/issue_821_nested_contract_seed_fallback_test.dart
```

  → `00:08 +0 -2: Some tests failed.` (both cyclic shapes, `Expected: <0> Actual: <255>`):

```text
00:05 +0 -1: a self-referential `$` contract seeds a bounded chain [E]
  Expected: <0>
    Actual: <255>
  Unhandled exception:
  Stack Overflow
00:08 +0 -2: a mutually recursive `$` contract pair seeds a bounded chain [E]
  Expected: <0>
    Actual: <255>
  Unhandled exception:
  Stack Overflow
```

**GREEN evidence — the same command, after the change:** `00:10 +3: All tests passed!`
(the third case is the unseedable-child carrier, which used to throw
`Parent2MockData … has no seedable value`).

What changed:

- every emitted `single()` takes an internal `{int depth = 0}` and opens with
  `_depthGuard` — past `_maxNestedSeedDepth` (8) it throws the same documented
  `UnsupportedError` an unseedable field does, instead of recursing;
- a nested seed passes `depth + 1`, and a dispatch node forwards the caller's
  `depth` into its rotation arm;
- a NULLABLE nested field, and every `List`/`Set`/`Map` element or value of one,
  seeds through the new `<Clean>MockData.maybeSingle(...)`, which answers `null`
  where `single()` refuses; the collection literal is null-aware (`[?…]`,
  `{?…}`, `{…: ?…}`), so that `null` becomes the EMPTY collection `origin/master`
  produced. A REQUIRED carrier still calls `single()`, which is the one shape
  that must propagate a refusal (it cannot omit the argument).
- the `!bare.contains('<')` half of the nested-contract test is now asserted:
  `test/golden/mock_data_compile_test.dart`'s "a generic contract field is still
  unseedable" fails the moment the clause is dropped (measured: `Expected: not
  contains 'box:'`), which is what keeps `$Box<int>` from naming a `BoxMockData`
  that a generic node never emits.

## Contract updates the behaviour change forces (with their own RED runs)

Two existing tests pinned the OLD contract — "a `$`-typed field is unseedable".
Both were reverted to their committed (pre-fix) state and run against the fixed
emitter, so the failures below are measured, not assumed.

```bash
cd zorphy && dart test -j 1 test/runtime/wire_kind_evaluated_test.dart
```

  → `00:00 +2 -1: seed classifier set preserves its exact members [E]: Some tests failed`
  (the literal member set no longer matches while `nestedEntity` is absent from
  it):

```text
  Expected: Set:[
  Actual: Set:[
```

```bash
cd zorphy && dart test -j 1 test/golden/mock_data_compile_test.dart
```

  → `00:00 +0 -1: a nullable unseedable field is omitted and the source compiles [E]: Some tests failed`

That case asserted a nullable `$Address` field is OMITTED as unseedable — it is
now seeded, so the case keeps its purpose with a type that is still outside the
surface (`Uri`), and the emitted source still analyzes clean under the case's
own `_analyzeEmitted` probe.

## No-regression checks

The slice the diff touches, all green (`dart test -j 2`):

- `test/release/wire_capability_matrix_test.dart` — **37 passing**, including the
  seed matrix's set-equality gate, which now demands `nested entity` coverage.
- `test/golden/mock_data_golden_test.dart`, `test/golden/mock_data_compile_test.dart`,
  `test/golden/enum_wire_golden_test.dart`, `test/golden/archetype_composer_golden_test.dart`
- `test/archetypes/zorphy_mock_edge_cases_test.dart`
- `test/generation/polymorphic_mock_data_test.dart`,
  `test/generation/wire_fixtures_fuzz_test.dart`,
  `test/generation/enum_wire_boundary_test.dart`,
  `test/generation/intent_wire_boundary_test.dart`
- `test/contract_test/contract_test_ast_emitter_test.dart`
- `test/runtime/wire_kind_evaluated_test.dart`,
  `test/release/mutation_scope_inventory_test.dart`
- `test/emission/issue_821_nested_contract_mock_seed_test.dart` — the new case

Whole slice: `00:27 +100: All tests passed!`. `dart format` and
`dart analyze` on the touched paths: `No issues found!`.

## No-regression checks — Cycle 3 (review round)

The same slice, re-run on the bounded emitter, plus the new case and the two
goldens the bounding touched. `issue_284_generated_defects_test.dart`'s `#284.2`
case was ALREADY red on this branch and unrelated to the review: its "unseedable
element" was a nested `$FieldViolation`, which #821 itself made seedable, so the
empty-list fallback it asserts could no longer apply. It keeps its purpose with
`List<Uri>`, and its "the builder does not refuse" assertion reads the refusal
MESSAGE rather than the `UnsupportedError` symbol — every emitted class now
carries `maybeSingle`, which names that error while catching it.

Slice result and the exact command are in the PR's fixes summary
(`sliced:` line); the full `dart test` is deferred to the merge gate
(forklift#1184 — the merge task is the fleet's only whole-suite owner).

## Cycle 4 — the nested-contract predicate is an identifier, not a prefix (review round, PR #828)

`_isNestedContract` was `type.startsWith('$') && !type.contains('<')`, so a
callback type `$Child Function()` passed it and the seeder emitted
`Child Function()MockData.maybeSingle(...)` — source that is not Dart. The
predicate now matches a BARE contract reference only
(`^\$[A-Za-z_][A-Za-z0-9_]*$`), which keeps `$Child` and still refuses
`$Box<int>` and `$Child Function()`.

**RED evidence is the new compile case, run before the predicate change:**

```bash
cd zorphy && dart test -j 1 test/golden/mock_data_compile_test.dart \
  --name 'a function-typed contract field is not a nested contract'
```

  → `00:00 +0 -1: … a function-typed contract field is not a nested contract [E]`

```text
  Expected: not contains 'callback:'
    Actual: 'class Cfg4MockData {Cfg4MockData._();\n'
              …
              'return  Cfg4.fromTrusted(id: \'id-${seed}\', callback: Child Function()MockData.maybeSingle(seed: seed, depth: depth + 1), );}\n'
```

**GREEN evidence is the same command, run after the change:**

  → `00:01 +1: All tests passed!`

**No-regression slice** (`dart test -j 2`, the #821 pair, the compile golden and
the matrix), all green: `00:41 +20: All tests passed!`
