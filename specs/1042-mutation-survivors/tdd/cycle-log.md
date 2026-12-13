# Spec 1042 — the ten survivors: TDD cycle log

Feature: kill the ten undetected mutants CI run
[49064739574](https://github.com/arrrrny/zorphy/actions/runs/49064739574)
reported on `master`, honestly — an assertion where one was missing, a source
reshape where the mutation was unobservable, and never an exclusion.

Each cycle below is one mutant. The protocol is the same for all ten and is
stated once here: apply the exact mutation CI reported to the source, run the
test that is supposed to kill it (RED), revert the mutation by restoring a
private backup of the file (never `git checkout --`, which would also discard
the reshape this PR ships), and run the same command again (GREEN). Commands run
from the package directory named in the cycle. **No whole-repo sweep was run** —
a full shard is hours on a loaded machine, and the hand-applied pairs are the
evidence.

---

## Cycle 1 — `zorphy_annotation/lib/src/patch.dart:18`, the `Patch` deprecation message

Mutation: `'Will be removed in 3.9.0.'` → `'Will be removed in -3.9.0.'` in the
`@Deprecated` block above `abstract class Patch<T>`. Nothing asserted the text,
so a mangled version shipped silently to every consumer reading a warning.

**RED evidence (commands run):**

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +0 -1: deprecation notices Patch names its replacement and its removal version [E]
  Expected: ['Use ZorphyPatch<T>, the Zorphy v3 patch contract. ', 'Will be removed in 3.9.0.']
    Actual: ['Use ZorphyPatch<T>, the Zorphy v3 patch contract. ', 'Will be removed in -3.9.0.']
00:00 +1 -1: Some tests failed.
dart test test/deprecation_notices_test.dart → 00:00 +1 -1: Some tests failed.
```

**GREEN:** the test reads the declaration's `@Deprecated(...)` block and pins both
literals the analyzer folds into the message.

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +2: All tests passed!
```

---

## Cycle 2 — `zorphy_annotation/lib/src/patch.dart:595`, `ListUpsert.hashCode`

Mutation: `Object.hash(index, key, value)` → `Object.hash(index, value, key)`.
`==` compares all three parts, so the hash has to fold all three in declaration
order; nothing asserted a patch-op hash.

**RED evidence (commands run):**

```
$ dart test test/patch_collections_test.dart          # zorphy_annotation/
00:00 +33 -3: Some tests failed.

Failing tests:
  test/patch_collections_test.dart: ListUpsert identity hashes index, key and value in declaration order
  test/patch_collections_test.dart: ListUpsert identity an unkeyed upsert hashes a null key between index and value
  test/patch_collections_test.dart: ListUpsert identity swapping key and value swaps the two hashes, never merges them

$ dart test test/patch_collections_test.dart -n 'hashes index'      # the first one, in detail
00:00 +0 -1: ListUpsert identity hashes index, key and value in declaration order [E]
  Expected: <255409265>          # Object.hash(1, 'k', 50)
    Actual: <435765144>          # Object.hash(1, 50, 'k')
dart test test/patch_collections_test.dart -n 'hashes index' → 00:00 +33 -3: Some tests failed.
```

**GREEN:** `op.hashCode == Object.hash(index, key, value)` for a keyed upsert, for
an unkeyed one (a `null` key in the middle slot), and for a key/value swap.

```
$ dart test test/patch_collections_test.dart          # zorphy_annotation/
00:00 +36: All tests passed!
```

---

## Cycle 3 — `zorphy_annotation/lib/src/patch_base.dart:174`, the non-finite-double diagnostic

Mutation: `'a non-finite double has no wire form'` → `'a non+finite double …'`.
The existing coverage asserted the error's type only; the message is what tells a
consumer why a `NaN` cannot travel.

**RED evidence (commands run):**

```
$ dart test test/runtime/patch_base_evaluated_test.dart          # zorphy/
00:00 +24 -1: PatchBase toWire conversion rejects a non-finite double [E]
  which has `message` with value 'a non+finite double has no wire form' which is different.
  Expected: a non-finite do ...   Actual: a non+finite do ...
00:00 +26 -1: Some tests failed.
dart test test/runtime/patch_base_evaluated_test.dart → 00:00 +26 -1: Some tests failed.
```

**GREEN:** the same test pins `ArgumentError.message` and `ArgumentError.name`.

```
$ dart test test/runtime/patch_base_evaluated_test.dart          # zorphy/
00:00 +27: All tests passed!
```

---

## Cycle 4 — `zorphy_annotation/lib/src/archetype_bases.dart:72`, the `toWire` recursion bound

Mutation: the `64` default → `-64`. **This was close to equivalent by
construction**: a default on an abstract declaration is never executed —
every implementation carries its own — so no assertion could observe it. Rule 8
says reshape the source, not exclude the file. The number is now the public
constant `zorphyWireMaxDepth = 64`, referenced by the declaration's default and
by the implementations that mirror it, so the contract test can assert both the
value and the bound a no-argument `toWire()` applies.

**RED evidence (commands run):**

```
$ dart test test/archetype_bases_test.dart            # zorphy_annotation/
00:00 +2 -3: Some tests failed.
  Failing: zorphyWireMaxDepth is the published recursion bound
           zorphyWireMaxDepth bounds the no-argument toWire()
             Bad state: max_depth_exceeded: depth 0 > maxDepth -64
           ZorphyPolymorphicBase a no-argument toWire() is callable through the base type
             Bad state: max_depth_exceeded: depth 3 > maxDepth -64
dart test test/archetype_bases_test.dart → 00:00 +2 -3: Some tests failed.
```

**GREEN:** the constant is 64, a no-argument `toWire()` succeeds at depth 64 and
fails at 65, and a caller-supplied bound still narrows it.

```
$ dart test test/archetype_bases_test.dart            # zorphy_annotation/
00:00 +5: All tests passed!
```

---

## Cycle 5 — `zorphy_annotation/lib/src/merge_mode.dart:10`, "shared+part"

Mutation: `'shared-part'` → `'shared+part'` in `MergeMode`'s deprecation message —
the half that names the replacement mechanism.

**RED evidence (commands run):**

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +1 -1: deprecation notices MergeMode names its replacement and its removal version [E]
  Which: at location [0] is 'Use the Zorphy v3 shared+part builder instead of merge modes. '
00:00 +1 -1: Some tests failed.
dart test test/deprecation_notices_test.dart → 00:00 +1 -1: Some tests failed.
```

**GREEN:**

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +2: All tests passed!
```

---

## Cycle 6 — `zorphy_annotation/lib/src/merge_mode.dart:11`, the removal version

Mutation: `'Will be removed in 3.9.0.'` → `'-3.9.0.'` on the same annotation.

**RED evidence (commands run):**

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +1 -1: deprecation notices MergeMode names its replacement and its removal version [E]
  Which: at location [1] is 'Will be removed in -3.9.0.' instead of 'Will be removed in 3.9.0.'
00:00 +1 -1: Some tests failed.
dart test test/deprecation_notices_test.dart → 00:00 +1 -1: Some tests failed.
```

**GREEN:**

```
$ dart test test/deprecation_notices_test.dart        # zorphy_annotation/
00:00 +2: All tests passed!
```

---

## Cycle 7 — `zorphy/lib/src/parser/archetype_parser.dart:320`, `isSymbol`'s `&&` → `||`

Mutation: `!entry.isNull && (entry.type?.isDartCoreSymbol ?? false)` →
`!entry.isNull || …` inside `_readIndexComponents`.

The mutation is only observable where a **non-null non-symbol** entry reaches the
scalar branch: the list branch masks it (`isSymbol(entry) && symbol != null`, and
a non-symbol's `toSymbolValue()` is null either way), and a `null` entry answers
"not a symbol" under both forms. So the kill is a scalar non-symbol component —
`@ZorphyIndex(42)` — which must be reported malformed instead of crashing the
builder on `value.toSymbolValue()!`. The null-entry case is asserted too, because
it is the branch `isNull` names, but it is not the flipping one, and saying so
is cheaper than a reader wondering why it stayed green.

**RED evidence (commands run):**

```
$ dart test test/runtime/archetype_parser_evaluated_test.dart -n 'flags a'   # zorphy/
00:16 +0 -1: flags a scalar index component that is not a Symbol [E]
  Null check operator used on a null value
  package:zorphy/src/parser/archetype_parser.dart 336:53  ArchetypeParser._readIndexComponents
00:16 +1 -1: Some tests failed.
dart test test/runtime/archetype_parser_evaluated_test.dart -n 'flags a' → 00:16 +1 -1: Some tests failed.
```

**GREEN:** both a scalar non-symbol and a `null` entry are reported malformed
while the valid siblings survive.

```
$ dart test test/runtime/archetype_parser_evaluated_test.dart -n 'flags a'   # zorphy/
00:13 +2: All tests passed!
```

---

## Cycle 8 — `zorphy/lib/src/parser/polymorphic_ir.dart:665`, `isComputedMember`'s `==` → `!=`

Mutation: `if (getter.name == name) return true;` → `!=` in the ancestor loop, so
the answer became "true for any name except the one the ancestor computes". No
test called `isComputedMember` at all, although every emitter does.

**RED evidence (commands run):**

```
$ dart test test/runtime/polymorphic_ir_evaluated_test.dart      # zorphy/
00:00 +22 -3: Some tests failed.
  Failing: true for a name an ancestor computes
           false for a name only an ancestor does not compute either
           a node computes its own name independently of its ancestors
dart test test/runtime/polymorphic_ir_evaluated_test.dart → 00:00 +22 -3: Some tests failed.
```

**GREEN:** own name, ancestor name, absent name, and a node that computes nothing
all answer correctly.

```
$ dart test test/runtime/polymorphic_ir_evaluated_test.dart      # zorphy/
00:00 +25: All tests passed!
```

---

## Cycle 9 — `zorphy/lib/src/merge/merge_orchestrator.dart:19`, "shared+part"

Mutation: `'shared-part'` → `'shared+part'` in `MergeOrchestrator`'s deprecation
message.

**RED evidence (commands run):**

```
$ dart test test/runtime/merge_orchestrator_survivors_test.dart  # zorphy/
00:00 +0 -1: MergeOrchestrator deprecation notice (L19, L20) names the shared-part builder as the replacement [E]
  Which: at location [0] is 'Use the Zorphy v3 shared+part builder instead of region merging. '
00:00 +1 -1: Some tests failed.
dart test test/runtime/merge_orchestrator_survivors_test.dart → 00:00 +1 -1: Some tests failed.
```

**GREEN:**

```
$ dart test test/runtime/merge_orchestrator_survivors_test.dart  # zorphy/
00:00 +2: All tests passed!
```

---

## Cycle 10 — `zorphy/lib/src/merge/merge_orchestrator.dart:20`, the removal version

Mutation: `'Will be removed in 3.9.0.'` → `'-3.9.0.'` on the same annotation.

**RED evidence (commands run):**

```
$ dart test test/runtime/merge_orchestrator_survivors_test.dart  # zorphy/
00:00 +0 -2: MergeOrchestrator deprecation notice (L19, L20) promises removal in 3.9.0 [E]
  Expected: 'Will be removed in 3.9.0.'
    Actual: 'Will be removed in -3.9.0.'
00:00 +0 -2: Some tests failed.
dart test test/runtime/merge_orchestrator_survivors_test.dart → 00:00 +0 -2: Some tests failed.
```

**GREEN:**

```
$ dart test test/runtime/merge_orchestrator_survivors_test.dart  # zorphy/
00:00 +2: All tests passed!
```

---

## Where the assertions live (and why there)

The mutation scope grades a file only through the commands its ladder declares:
`dart test --exclude-tags analyzer test/runtime` and `--tags analyzer` in
`zorphy/`, one named four-file command, then `dart test` in `zorphy_annotation/`.
An assertion in `zorphy/test/release/` or `zorphy/test/parser/` is true and
grades nothing, because the sweep never runs those trees for these files. So the
`zorphy`-side pins sit in `test/runtime/` (the cheap rung) and the
`zorphy_annotation`-side ones in that package's own suite (the last rung).
