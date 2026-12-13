# Spec 1049 — the seventeen survivors: TDD cycle log

Feature: kill the seventeen undetected mutants of shards 6, 12 and 14 that CI
run [49064739574](https://github.com/arrrrny/zorphy/actions/runs/49064739574)
reported on `master`, honestly — an assertion where one was missing, a source
reshape where the mutation was unobservable, and never an exclusion.

Each cycle below is one mutant. The protocol is the same for all seventeen and is
stated once here: apply the exact mutation CI reported to the source, run the
suite that is supposed to kill it (RED), revert the mutation from a private
backup of the file (never `git checkout --`, which would also discard the
reshape this PR ships), and run the same command again (GREEN). Commands run
from `zorphy/`. **No whole-repo sweep was run** — a full shard is hours on this
loaded machine, and the hand-applied pairs are the evidence.

---

## Step 0 — the measurement, before any fix

Every mutant was applied to `origin/master`'s sources and run against its paired
suite **before** this PR added anything. All seventeen SURVIVED. That is the
finding that shaped the PR: the suites already sit in the ladder's first leg
(`test/runtime`), so the gap was coverage, not reach.

```
$ dart test -j 2 test/runtime/project_validator_test.dart      # 83 tests, ~32.6 s cold
pv449  → SURVIVED   00:02 +83: All tests passed!
pv514  → SURVIVED   00:02 +83: All tests passed!
pv515  → SURVIVED   00:02 +83: All tests passed!
pv555  → SURVIVED   00:02 +83: All tests passed!
pv610  → SURVIVED   00:01 +83: All tests passed!
pv696  → SURVIVED   00:02 +83: All tests passed!

$ dart test -j 2 test/runtime/entity_config_test.dart          # 46 tests, ~4 s
ec51_or / _ne / _eq0 / _gt0 / _neg / _minus1 / ec67
       → SURVIVED   00:00 +46: All tests passed!   (each one)

$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart   # 5 tests, ~3 s
cj82   → SURVIVED   00:00 +5: All tests passed!
cj83a  → SURVIVED   00:00 +5: All tests passed!
cj83b  → SURVIVED   00:00 +5: All tests passed!

$ dart test -j 2 test/runtime/migrate_v3_runner_test.dart      # 30 tests, ~16.6 s
mv262  → SURVIVED   00:01 +30: All tests passed!
```

### The canonical_json equivalence measurement

Three of the seventeen (`cj82`, `cj83a`, `cj83b`) could not be killed by *any*
assertion through the public predicate, so they were measured rather than
guessed. A deterministic probe printed `hasCanonicalJsonForm` for 35 hand-picked
types and then for 3,316 fuzzed strings drawn from the whole depth alphabet
(`< > ( ) [ ] ,`, `a`, space, `String`, five container prefixes):

```
$ dart test test/_probe_fuzz_test.dart    # 3,316 inputs
cj82   IDENTICAL -> unobservable
cj83a  IDENTICAL -> unobservable
cj83b  IDENTICAL -> unobservable
```

No input separates them: a `(`/`[` argument is never canonical, and a `true`
answer never contains one, so a wrong depth count cannot flip the verdict. Rule 8
then asks for a source reshape — the splitter became the public seam
`splitTypeArguments` — not an exclusion.

---

## Cycle 1 — `project_validator.dart:449`, the `isEntity` gate

Mutation: `if (typeName == 'ZorphyEntity') isEntity = true;` → `!=`.
`_indexComponentsOf` returns `isEntity ? indexes : null`, so negating the test
makes ANY annotation mark the class an entity and starts reporting its indexes.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:02 +81 -1: ProjectValidator indexes (issue #996) only an @ZorphyEntity's indexes are checked [E]
00:03 +86 -2: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:03 +86 -2: Some tests failed.
```

**GREEN:** a plain class carrying `@ZorphyIndex(#ghost)` but no `@ZorphyEntity`
reports nothing — the index belongs to a non-entity.

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:03 +88: All tests passed!
```

---

## Cycle 2 — `project_validator.dart:514`, the two-dot `<Entity>Fields` receiver (whole condition)

Mutation: `if (inner is PrefixedIdentifier && inner.prefix.name == '${entityName}Fields') {`
→ `if (!(…)) {`. The branch serves `ListingFields.<field>.<field>`; negated, it
drops that receiver and accepts every other one instead.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:03 +85 -1: ProjectValidator indexes (issue #996) a two-dot receiver resolves through its <Entity>Fields prefix [E]
00:03 +87 -1: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:03 +87 -1: Some tests failed.
```

**GREEN:** both polarities in one fixture — `ListingFields.address.zone.equals(…)`
warns about `zone`, and `other.company.city.equals(…)` does not warn about `city`.

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:03 +88: All tests passed!
```

---

## Cycle 3 — `project_validator.dart:515`, the same receiver, `==` → `!=`

Mutation: `inner.prefix.name == '${entityName}Fields'` → `!=`. Same branch,
inverted membership: the entity receiver is dropped and a look-alike is kept.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:02 +85 -1: ProjectValidator indexes (issue #996) a two-dot receiver resolves through its <Entity>Fields prefix [E]
00:03 +87 -1: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:03 +87 -1: Some tests failed.
```

**GREEN:** the same two-polarity assertion — `zone` warned, `city` silent.

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:03 +88: All tests passed!
```

---

## Cycle 4 — `project_validator.dart:555`, the local-variable shadow set (whole condition)

Mutation: `if (list is VariableDeclarationList && owner is! FieldDeclaration &&
owner is! TopLevelVariableDeclaration)` → the whole condition negated. Real
locals then stop shadowing entity fields, and field declarations start counting
as locals.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:02 +84 -1: ProjectValidator indexes (issue #996) a local variable shadows a same-named entity field [E]
00:02 +87 -1: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:02 +87 -1: Some tests failed.
```

**GREEN:** `final price = 10; price.equals(10);` inside a helper is a query on
the local, not on `$Listing.price`, so no W001. (The pre-existing test used a
*parameter*, which the untouched `FormalParameterList` arm still collects — which
is exactly why it never saw this mutant.)

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:02 +88: All tests passed!
```

---

## Cycle 5 — `project_validator.dart:610`, the field owner comparison

Mutation: `if (className != entityName && className != '\$$entityName') continue;`
→ the first comparison becomes `==`. A field is a member of the contract when the
class is `<Name>` OR `$<Name>`; the mutant skips the concrete `<Name>` class and
loses every field declared only there.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:01 +82 -1: ProjectValidator indexes (issue #996) a field on the concrete entity class covers an index [E]
00:02 +87 -1: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:02 +87 -1: Some tests failed.
```

**GREEN:** `@ZorphyIndex(#nickname)` is satisfied by a `nickname` getter declared
on the concrete `Listing` class, not on `$Listing`.

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:02 +88: All tests passed!
```

---

## Cycle 6 — `project_validator.dart:696`, the duplicate-component guard

Mutation: `if (!seen.add(component)) {` → `if (!(!seen.add(component))) {`,
i.e. `seen.add(...)` — which is true for the FIRST component, so every index now
reads as a duplicate.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:01 +83 -1: ProjectValidator indexes (issue #996) a distinct component list is not reported as repeated [E]
00:01 +87 -1: Some tests failed.
dart test -j 2 test/runtime/project_validator_test.dart → 00:01 +87 -1: Some tests failed.
```

**GREEN:** `@ZorphyIndex(#sellerId)` on a declared field reports no "more than
once" finding. The existing `[#id, #id]` test reports the duplicate either way,
which is why it could not see this.

```
$ dart test -j 2 test/runtime/project_validator_test.dart
00:01 +88: All tests passed!
```

---

## Cycle 7 — `entity_config.dart:51`, the `--index` marker arm: `&&` → `||`

Mutation: `if (marker >= 0 && text.substring(marker + 1).trim() == 'unique')` →
`||`. The right operand is evaluated for text with no colon, where
`marker + 1 == 0` slices the WHOLE string, so `--index sellerId:desc` becomes
`unique: true` and loses its `desc` component.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +3 -1: IndexDefinition.parse --index a non-`unique` suffix stays a literal component [E]
00:00 +54 -2: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +54 -2: Some tests failed.
```

**GREEN:** `parse('sellerId:desc')` keeps `sellerId:desc` as one component with
`unique == false`.

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 8 — `entity_config.dart:51`, the same arm: `==` → `!=`

Mutation: `text.substring(marker + 1).trim() == 'unique'` → `!=`. Now a
non-`unique` suffix is stripped as if it were the flag, and the flag itself is
rejected.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +1 -1: IndexDefinition.parse --index a trailing `:unique` suffix is a flag, not a component [E]
00:00 +51 -5: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +51 -5: Some tests failed.
```

**GREEN:** `parse('sellerId,sku:unique')` yields components `[sellerId, sku]` and
`unique == true`.

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 9 — `entity_config.dart:51`, the marker bound: `>= 0` → `== 0`

Mutation: `marker >= 0` → `marker == 0`. Only a marker at index 0 counts, so a
normal `field:unique` keeps its suffix as a component.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +1 -1: IndexDefinition.parse --index a trailing `:unique` suffix is a flag, not a component [E]
00:00 +53 -3: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +53 -3: Some tests failed.
```

**GREEN:** `parse('sellerId,sku:unique')` strips the suffix and sets the flag.

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 10 — `entity_config.dart:51`, the marker bound: `>= 0` → `> 0`

Mutation: `marker >= 0` → `marker > 0`. The marker AT index 0 is then ignored, so
`--index :unique` stops consuming the flag and ships `:unique` as a field name.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +5 -1: IndexDefinition.parse --index a marker at index 0 consumes the empty component list [E]
00:00 +55 -1: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +55 -1: Some tests failed.
```

**GREEN:** `parse(':unique')` consumes the marker, leaves no components, and is
rejected with `ArgumentError` ("name at least one field").

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 11 — `entity_config.dart:51`, the whole arm negated

Mutation: `if (marker >= 0 && …) {` → `if (!(marker >= 0 && …)) {`. For a list
with no colon the condition is false, and negated it enters the branch and slices
`substring(0, -1)`.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +0 -1: IndexDefinition.parse --index a bare component list sets no uniqueness flag [E]
00:00 +48 -8: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +48 -8: Some tests failed.
```

**GREEN:** `parse('sellerId,sku')` returns both components with
`unique == false` (the mutant throws `RangeError`).

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed.
```

---

## Cycle 12 — `entity_config.dart:51`, `marker + 1` → `marker - 1`

Mutation: `text.substring(marker + 1)` → `text.substring(marker - 1)`. The tail
now starts one character early, so `:unique` reads as `::unique` and the flag is
never recognised.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +1 -1: IndexDefinition.parse --index a trailing `:unique` suffix is a flag, not a component [E]
00:00 +53 -3: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +53 -3: Some tests failed.
```

**GREEN:** `parse('sellerId,sku:unique')` recognises the flag.

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 13 — `entity_config.dart:67`, the duplicate-field guard

Mutation: `if (!seen.add(field)) {` → `if (!(!seen.add(field))) {`. The first
component is always reported as a duplicate.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +0 -1: IndexDefinition.parse --index a bare component list sets no uniqueness flag [E]
00:00 +49 -7: Some tests failed.
dart test -j 2 test/runtime/entity_config_test.dart → 00:00 +49 -7: Some tests failed.
```

**GREEN:** `parse('a,b,c:unique')` accepts three distinct components.

```
$ dart test -j 2 test/runtime/entity_config_test.dart
00:00 +56: All tests passed!
```

---

## Cycle 14 — `canonical_json.dart:82`, the `(` / `[` depth arms

Mutation: `if (char == '<' || char == '(' || char == '[') depth++;` →
`if (char == '<' || (char == '(' && char == '[')) depth++;`. The parenthesised
and bracketed arms die (no character is both), so a comma inside `(…)` or `[…]`
is read as top-level.

Unobservable through `hasCanonicalJsonForm` (3,316 fuzzed inputs, step 0), so the
source was reshaped: `_splitTypeArguments` → the public seam
`splitTypeArguments`, whose contract the suite now asserts directly.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +7 -1: splitTypeArguments depth tracking (batch 2) a parenthesised argument is one component [E]
00:00 +8 -2: Some tests failed.
dart test -j 2 test/runtime/canonical_json_survivors_test.dart → 00:00 +8 -2: Some tests failed.
```

**GREEN:** `splitTypeArguments('void Function(int, String), int')` is
`['void Function(int, String)', ' int']`, and `('a[b, c], d')` is
`['a[b, c]', ' d']`.

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +10: All tests passed!
```

---

## Cycle 15 — `canonical_json.dart:83`, the `>` / `)` depth arms

Mutation: `if (char == '>' || char == ')' || char == ']') depth--;` →
`if ((char == '>' && char == ')') || char == ']') depth--;`. Only `]` closes a
group, so a closed generic never returns the depth to zero and the comma after it
is treated as nested.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +6 -1: splitTypeArguments depth tracking (batch 2) a closed generic returns the depth to zero [E]
00:00 +8 -2: Some tests failed.
dart test -j 2 test/runtime/canonical_json_survivors_test.dart → 00:00 +8 -2: Some tests failed.
```

**GREEN:** `splitTypeArguments('List<int>, String')` is
`['List<int>', ' String']`.

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +10: All tests passed!
```

---

## Cycle 16 — `canonical_json.dart:83`, the `)` / `]` depth arms

Mutation: `if (char == '>' || char == ')' || char == ']') depth--;` →
`if (char == '>' || (char == ')' && char == ']')) depth--;`. A closing paren no
longer decreases the depth, so the comma after a function type is nested.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +7 -1: splitTypeArguments depth tracking (batch 2) a parenthesised argument is one component [E]
00:00 +8 -2: Some tests failed.
dart test -j 2 test/runtime/canonical_json_survivors_test.dart → 00:00 +8 -2: Some tests failed.
```

**GREEN:** the function-type split stays two components.

```
$ dart test -j 2 test/runtime/canonical_json_survivors_test.dart
00:00 +10: All tests passed!
```

---

## Cycle 17 — `migrate_v3_runner.dart:262`, the union-find merge

Mutation: `if (rootA != rootB) _parent[rootB] = rootA;` → `==`. The merge then
only fires when the roots are already equal — a silent no-op, so a `part`/`part
of` pair never becomes one library and an archetype declared in a part is
invisible to the file that imports the library.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/migrate_v3_runner_test.dart
00:01 +23 -1: whole-tree knowledge an archetype declared in a part is visible to an importer [E]
00:01 +30 -1: Some tests failed.
dart test -j 2 test/runtime/migrate_v3_runner_test.dart → 00:01 +30 -1: Some tests failed.
```

**GREEN:** the importer of a library whose archetype lives in a `part` still gets
`StreamedResponse is a subtype of generated archetype Response`.

```
$ dart test -j 2 test/runtime/migrate_v3_runner_test.dart
00:01 +31: All tests passed!
```

---

## Step 18 — the ladder claim, measured

The brief asked for a fourth rung. Before adding one, the claim behind it was
measured: the four paired suites already sit in leg 1 (`test/runtime`), shard 6
carries leg 1 verbatim, and the exact leg-1 command detects a batch-2 mutant.

```
$ git apply <pv449 mutant>                      # then, verbatim leg 1:
$ dart test -j 2 --exclude-tags analyzer test/runtime
01:06 +1286 -1: test/runtime/project_validator_test.dart: ProjectValidator indexes (issue #996) only an @ZorphyEntity's indexes are checked [E]
01:12 +1439 -2: Some tests failed.
dart test -j 2 --exclude-tags analyzer test/runtime → 01:12 +1439 -2: Some tests failed.
```

A rung naming `test/cli/services/project_validator_test.dart` would run the SAME
shared body for zero new coverage, at ~8 s per survivor warm / ~32 s cold. So
`zorphy/mutation-scope.xml` gains a comment recording the file→leg mapping, and
no new `<command>`. AGENTS.md rule 13: name the exact files, never charge the
sweep for a duplicate.
