# TDD Cycle Log — 844: generated `ZorphyIntentDescriptor`

Scope: the intent identity surface — `ZorphyIntent(name:)`, the IR's resolved
`intentName`, and the generated `descriptor` every `@ZorphyIntent` class carries.

Files: `zorphy_annotation/lib/src/archetypes.dart`,
`zorphy_annotation/lib/src/zorphy_intent_descriptor.dart` (new),
`zorphy/lib/src/parser/{archetype_parser,hierarchy_resolver,polymorphic_ir}.dart`,
`zorphy/lib/src/emitters/intent_emitter.dart`.

## Cycle 1 — RED: no descriptor, no declared intent name

The implementation was written first and then removed (`git stash push -- zorphy/lib
zorphy_annotation/lib`) so the new suite ran against the pre-change sources — the
only honest way to see this test fail for the right reason, since the surface it
asserts did not exist before.

```bash
cd zorphy
dart test -j 2 test/emission/intent_descriptor_test.dart
```

**RED evidence:**

  → compile errors, loader failure (`00:00 +0 -1: Some tests failed`):

```text
00:00 +0: loading test/emission/intent_descriptor_test.dart
00:00 +0 -1: loading test/emission/intent_descriptor_test.dart [E]
  Failed to load "test/emission/intent_descriptor_test.dart":
  test/emission/intent_descriptor_test.dart:212:23: Error: The getter 'intentName' isn't defined for the type 'ZorphyNodeIr'.
   - 'ZorphyNodeIr' is from 'package:zorphy/src/parser/polymorphic_ir.dart' ('lib/src/parser/polymorphic_ir.dart').
   ...
00:00 +0 -1: Some tests failed.

Failing tests:
  test/emission/intent_descriptor_test.dart: loading test/emission/intent_descriptor_test.dart
```

## Cycle 2 — GREEN: the descriptor surface

```bash
cd zorphy
dart test -j 2 test/emission/intent_descriptor_test.dart
```

  → `00:09 +7: All tests passed!`

```text
00:06 +1: ... every intent node carries a descriptor registry field
00:06 +2: ... a payload field named `descriptor` moves the registry
00:06 +3: ... the IR resolves the declared name, class name by default
00:07 +4: ... descriptor agrees with the annotation on every node
00:07 +5: ... descriptor.fromWire agrees with the static fromWire
00:09 +5: ... the shared example fixture covers both replay decisions
00:09 +6: ... the emitted identity surface needs no runtimeType.toString()
00:09 +7: All tests passed!
```

## Cycle 3 — RED→GREEN: the suites that pinned the OLD identity name

`intentName` was `discriminatorValue` (snake_case of the class name). It is now
the DECLARED name — the class name by default — while `toWire()` keeps writing
the snake_case dispatch tag, so the wire payload never moves. Three existing
assertions pinned the old value and had to change with the behavior:

```bash
cd zorphy
dart test -j 2 test/generation/polymorphic_intent_digest_test.dart \
  test/generation/intent_wire_boundary_test.dart
```

  → `00:21 +26 -3: Some tests failed.` — `inspect_product_intent` vs
  `InspectProductIntent`, `ping_intent` vs `PingIntent`, and the label list;
  then, after the assertions were updated:

  → `00:20 +29: All tests passed!`

## Cycle 4 — mutation: the new annotation source is 100% killed

```bash
cd zorphy
dart run mutation_test -f all -o /tmp/issue-844-mut-9e9736b2/out \
  /tmp/issue-844-mut-9e9736b2/manifest.xml   # one file: zorphy_intent_descriptor.dart
```

**RED evidence (behaviour-preserving):**

  → `Undetected Mutations: 0 (0.00%)` on HEAD (the file is new, so the pre-change
  mutant surface does not exist; the sweep measures what these tests kill):

```text
Found 1 mutations in 1 source files!
../zorphy_annotation/lib/src/zorphy_intent_descriptor.dart : 1 mutations
OK: 0/1 (0.00%) mutations were not detected!
Total tests: 1
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Elapsed: 0:01:11.566929
Success: true, Quality rating: A
```

`intent_emitter.dart` stays on the declared-unswept registry
(`zorphy/mutation-sweep-backlog.txt`), with its count RE-MEASURED in this change:
**30 mutants, 30 survived, 25m34s**. It cannot be promoted yet, and this is a
measured fact rather than an opinion: the sweep's test command
(`scripts/mutation_test_command.sh`) runs `test/runtime` only, and this emitter's
output is asserted in `test/generation` / `test/emission`, so the graded slice
never reaches it. Promotion therefore needs runtime-tagged coverage of the
emitter first — follow-up, not something one PR can honestly claim.

```text
Found 30 mutations in 1 source files!
lib/src/emitters/intent_emitter.dart : 30 mutations
FAILED: 30/30 (100.00%) mutations were not detected!
Undetected Mutations: 30 (100.00%)
Elapsed: 0:25:34.284926
Success: false, Quality rating: F
```

**Gotcha (cost a red audit run):** a `mutation_test` sweep MUTATES the source
under test in place. Running any other test concurrently reads a mutant: the
structural-guard audit failed with `Invalid modifier 'sync'` / `sync*` rewritten
to `sync/` mid-sweep, and one restored mutant (`||` for `&&` on the sealed-root
branch) leaked into an intermediate commit before the sweep restored the file.
Never run a second suite while a sweep is in flight, and re-read the swept file
before committing.

## Slice run before the push

```bash
cd zorphy && dart analyze lib/src/emitters/intent_emitter.dart \
  lib/src/parser/archetype_parser.dart lib/src/parser/hierarchy_resolver.dart \
  lib/src/parser/polymorphic_ir.dart test/emission/intent_descriptor_test.dart \
  test/release/intent_identity_runtime_type_test.dart \
  test/release/wire_capability_matrix_test.dart
```

Full suite deferred to the merge gate (forklift#1184: the merge task owns the
whole-suite run). Sliced runs executed here: `test/emission`,
`test/contract_test`, `test/runtime`, `test/generation/*intent*`,
`test/release/wire_capability_matrix_test.dart`,
`test/release/mutation_scope_inventory_test.dart`,
`test/release/intent_identity_runtime_type_test.dart`, and
`zorphy_annotation/test`.

## Cycle 5 — the descriptor literals preserve `$` and `\`

`literalString` without `raw: true` only escapes quotes and newlines, so a
declared intent name carrying `$` or `\` emitted code that interpolated or lost
characters. The descriptor's `intentName` / `discriminator` getters and the
instance `intentName` getter now emit content-preserving literals, and the
fixture carries a name with both characters.

**RED evidence (commands run, output excerpted):**

```bash
cd zorphy && dart test -j 2 test/emission/intent_descriptor_test.dart
```

```text
main.dart:1129:33: Error: The getter 'now' isn't defined for the type 'EscapedNameIntent'.
main.dart:1266:33: Error: The getter 'now' isn't defined for the type '_EscapedNameIntentDescriptor'.
String get intentName => 'pay$now\path';
```

**GREEN evidence.** Same command → `00:08 +9: All tests passed!`


## Cycle 6 — #1197: the canonical walk is bounded, cycle-safe and zero-normalized

`ZorphyIntentDigest._canonicalJson` recursed with no depth bound and no cycle
check, so a self-referential or deeply nested payload ended in
`StackOverflowError`; and `-0.0.toString()` is `-0.0` while `0.0` is `0.0`, so
two numerically identical payloads carried different digests.

The walk now carries `depth`/`maxDepth` (default `zorphyWireMaxDepth`, the
same `depth > maxDepth` convention the generated wire encoders use), an
identity-keyed active-path set for cycle detection, and folds `-0.0` onto
`0.0` before formatting. `int 0` still prints `0` (no `.0`), so the
int/double distinction is preserved.

New mirrored test: `zorphy_annotation/test/intent_test.dart`.

**RED evidence (run together with the collection-delta tests in the same
slice, output excerpted):**

```bash
cd zorphy_annotation && dart test -j 2 test/list_patch_delta_test.dart test/map_patch_delta_test.dart test/intent_test.dart
```

```text
→ `00:09 +6 -14: Some tests failed.`
  which is not an instance of 'ArgumentError'   (the cyclic list overflowed the stack)
  Expected: throws <Instance of 'ArgumentError'>
    Actual: <Closure: () => String>
     Which: returned 'ae8472094a818fb210051a6efb1481db03c3114ae04c0f635cae9d3f711c3544'   (nesting past the bound)
```

**GREEN evidence.** Same command → `00:04 +20: All tests passed!`

## Base repair: the signed-zero expectation follows #1197

**RED evidence** (the stale expectation on master):

- `cd zorphy && dart test test/runtime/intent_digest_evaluated_test.dart`
  → `00:32 +174 -1: Some tests failed.`
  - `Expected: '{"fields":{"value":-0.0},"intentName":"double"}'`
  - `Actual: '{"fields":{"value":0.0},"intentName":"double"}'`

**GREEN evidence**: the same command → `All tests passed!`. The case now pins
the fold instead of dropping it: `-0.0` and `0.0` share one canonical form and
one digest, exactly as `zorphy_annotation/test/intent_test.dart` already
asserts for #1197.
