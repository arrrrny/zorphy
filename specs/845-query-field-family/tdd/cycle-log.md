# Cycle Log — 845: complete filter/sort family per scalar field kind

Append-only evidence. One entry per red-green-refactor cycle. The issue body is
the requirement: `ZorphyField` must offer the whole filter/sort family for
`String`, `int`, `double`, `bool`, enums, `int …Millis` and the nullable
scalars, so a hot listing query is a typed predicate instead of a hand-written
`where((l) => …)` closure.

**Scope note.** This PR lands the *family* (the issue's first design item and
the base of its acceptance matrix). The composite-key group (`Fields.key`), the
`@ZorphyIndex` hint and the generated contract-matrix rows are blocked on
declared upstream work that is not in this tree — see the PR body.

**Test-first step.** Added the kind-matrix fixture (`Listing` + `ListingFields`:
`String/int/double/bool/enum/int-millis/String?/int?`) and the family
assertions to `zorphy_annotation/test/zorphy_field_test.dart`, and mirrored the
branch-covering assertions into
`zorphy/test/runtime/zorphy_query_predicates_evaluated_test.dart` — the file
set `scripts/mutation_test_command.sh` sweeps — BEFORE any production change.

**RED evidence (commands run, outputs excerpted):**

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart`
  run against the pristine `origin/master` lib sources with the new test file
  → `00:00 +0 -1: Some tests failed` (loader failure,
  `Failed to load "test/zorphy_field_test.dart"`):
  - `Error: The method 'oneOf' isn't defined for the type 'ZorphyField<Listing, ListingStatus>'.`
  - `Error: The method 'inRange' isn't defined for the type 'ZorphyField<Listing, double>'.`
  - `Error: The method 'inRange' isn't defined for the type 'ZorphyField<Listing, int>'.`
  - `Error: The method 'only' isn't defined for the type 'ZorphyField<Listing, bool>'.`
  - `Error: The method 'lessThan' isn't defined for the type 'ZorphyField<Listing, int?>'.`
  - `Error: The method 'lessThan' isn't defined for the type 'ZorphyField<Listing, String?>'.`
  - `Error: The method 'lessOrEqual' isn't defined for the type 'ZorphyField<Listing, int?>'.`
  - `Error: The method 'greaterOrEqual' isn't defined for the type 'ZorphyField<Listing, double>'.`
  - `Error: No named parameter with the name 'nullsFirst'.`
  - `Error: The getter 'nullsFirst' isn't defined for the type 'ZorphySort<Listing>'.`

  (That the ordering family is unreachable on `int?` / `String?` is the gap
  this cycle closes: those types satisfy neither
  `V extends Comparable<Object>`, so the extension never applied.)

**GREEN step.** Smallest change set that makes the family reachable:

- `zorphy_annotation/lib/src/zorphy_field.dart` — `oneOf(Set)`,
  `inRange(lo, hi)`, `lessOrEqual` / `greaterOrEqual`, the nullable-comparable
  extension (`ZorphyNullableComparableFieldX<T, V extends Comparable<Object>> on
  ZorphyField<T, V?>`), `ZorphyBoolFieldX.only(bool)`, and
  `asc({nullsFirst})` / `desc({nullsFirst})`.
- `zorphy_annotation/lib/src/zorphy_query_predicates.dart` — `ZorphySort`
  carries `nullsFirst` (wire key emitted only when `true`, so the default shape
  stays the two keys existing consumers read), `compare` honours it and orders
  `bool` (false first) and enums (declaration index); `_cmp` answers *no
  ordering* (`null`) instead of `0`, so a `null` field value never satisfies an
  ordering predicate — an unset `nextRefreshAtMillis` is not "due now".

**GREEN evidence (commands run, outputs excerpted):**

- `cd zorphy_annotation && dart test -j 2 test/zorphy_field_test.dart`
  → `00:00 +44: … bool fields order false before true` /
  `00:00 +45: All tests passed!`
- `cd zorphy_annotation && dart test -j 2 <every test/*.dart except
  annotations_test.dart>` → `00:01 +178: All tests passed!`
  (`test/annotations_test.dart` is red on `origin/master` too — it expects
  `ZorphyEntity` to declare exactly `{principalKey, discriminator,
  explicitSubTypes}` and master already carries `schemaVersion`,
  `migrateWire`, `migrateWireName`; unrelated to this change.)
- `cd zorphy && dart test -j 2 --exclude-tags analyzer test/runtime`
  → `00:44 +1104: All tests passed!` (the mutation sweep's kill set)
- `cd zorphy && dart test -j 2 --exclude-tags analyzer test/archetypes
  test/emission test/contract_test` → `04:29 +197: All tests passed!`
  (the generated `<Entity>Fields` goldens and decorator tests still compile
  against the widened `asc`/`desc`)
- `dart format --output=none --set-exit-if-changed <the four touched files>`
  → `Formatted 4 files (0 changed)`
- `dart analyze <the touched lib + test paths>` → `No issues found!` (both
  packages)

**Mutation kill check.** `mutation-scope.xml` grades both touched sources at
100 %, and the sweep's kill set is `test/runtime`, so the new branches are
asserted there and not only in the annotation package's paired test.

A focused local run over the two files
(`dart run mutation_test -f all -o <dir> <scope with both files>`, command
`dart test -j 2 test/runtime/zorphy_query_predicates_evaluated_test.dart`)
found `Found 108 mutations in 2 source files!` and swept **56/108 with no
survivor reported** before it was stopped: this host runs up to four agents and
the per-mutant cost was ~35-70 s, i.e. over an hour for the pair. **The 100 %
verdict is therefore the merge gate's** (`scripts/mutation_gate.sh`), not a
local claim — the assertions that kill those mutants are in `test/runtime`,
which is what the gate sweeps.
