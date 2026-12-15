# 1109 — mutation ratchet: survivors in the promoted batch

## Problem

The scheduled ratchet promoted a batch into the mutation scope and the sweep
came back with survivors, so it reverted the promotion. The report lists ten
blocks over two files; five are unique mutants:

- `zorphy/lib/src/emission/entity_descriptor_generator/sections_b.dart:149` —
  `if (singleKey)` → `if (!(singleKey))`.
- `zorphy/lib/src/emission/entity_descriptor_generator/statics.dart:15` —
  `.split(RegExp(r'[^A-Za-z0-9]+'))` mutated to `[^A-Za-z0-9]-`,
  `[^A+Za-z0-9]+`, `[^A-Za+z0-9]+` and `[^A-Za-z0+9]+`.

## Root cause

Per `AGENTS.md` rule 8 a survivor is a **missing assertion** or a source shape
that hides the change — never a new backlog entry. Both files are the first
case:

- `principalKeyOf` is emitted only for a scalar identity. The runtime suite
  asserted `return entity.id;`, but another emitted method also produces that
  line, so flipping the guard left every existing assertion true.
- `_indexIdentifier` is reached only through `indexesClasses()`, and no
  runtime test declared an index at all. The emission tests that do grade it
  live in `zorphy/test/emission/**`, which the mutation scope's ladder never
  runs.

## Fix

Two assertions in `zorphy/test/runtime/entity_descriptor_generator_test.dart`,
the file leg 1 of the ladder (`dart test --exclude-tags analyzer test/runtime`)
already runs:

1. `principalKeyOf is emitted for a scalar identity only` pins the method's
   signature for a single key and its absence for a composite identity (whose
   `.single` would also throw during emission).
2. `an index name camel-cases on every non-alphanumeric run` renders an index
   named `a+b-c` and pins the allocated member `aBC`; the name separates on
   both `+` and `-`, so every character-class variant changes the result.

## Scope

In scope: assertions in the suite the mutation ladder's first rung runs.
Out of scope: the manifest, the backlog and every exclusion — no scope was
widened, narrowed or excused. No `lib/**` source changed: the mutants are
killed by coverage, not excluded or reshaped.
