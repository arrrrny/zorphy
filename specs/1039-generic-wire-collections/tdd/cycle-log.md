# TDD Cycle Log — Issue #1039 (a generic `T` carrying a collection encodes)

Append-only evidence for the `zorphy/lib/src/emission/boundary_codec_emitter.dart`
change carried by `fix/issue-1039`. Companion to the mirrored suite
`zorphy/test/emission/boundary_codec_emitter_test.dart`.

The issue reports two things on the generated `toWire()` of a union leaf:

1. a nested archetype field is written as the live object instead of its wire
   map;
2. a generic field (`T data`) falls through to the primitive fallback, so a
   `List` payload under an unbounded `T` throws instead of encoding.

## Cycle 0 — the nested-archetype half does not reproduce on 3.7.0

A fixture mirroring the reported shape (a union leaf carrying another union's
field, resolved cross-library by its clean name, plus a `T?` sibling field) was
resolved and composed through the production `ArchetypeComposer`:

```
FIELD AsyncSliceFailed.failure type=AppFailure wire={AppFailure} enum={}
FIELD AsyncSliceFailed.staleData type=T wire={} enum={}
...
map['failure'] = this.failure.toWire(depth: depth + 1, maxDepth: maxDepth);
```

The emitter already encodes the nested archetype through its own wire form:
`wireElementTypes` (introduced by #1035) classifies the field as a wire type,
and the `zorphy-v3.7.0` tag contains that fix. No change is owed for part 1.

## Cycle 1 — RED: a collection payload under an unbounded `T` throws

**Test-first step.** The regression group was written before the emitter
handled collections: `AsyncSliceReady<T>(data: …).toWire()` (no encoder) must
encode a `List`, a nested `List`, a `Set`, a `Map`, and a `List` of archetypes,
while an unencodable element still throws.

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart --name "a generic T carrying a collection"`
  → `02:24 +3 -2: #1039 — a generic T carrying a collection encodes List, Set, Map and List<archetype> payloads encode [E]`
  → `Expected: contains 'data: [1, 2]'`
  → `Actual: 'threw:ArgumentError'`

**GREEN step.** The no-encoder fallback in `_encodeTypeParameter` became a
recursive `encode` local: scalars are encoded as before, a
`ZorphyPolymorphicBase` value goes through its own `toWire(depth: depth + 1)`,
an `Iterable` maps element-wise, a `Map` maps value-wise, and anything else
still throws `ArgumentError` (fail-closed is unchanged).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/emission/boundary_codec_emitter_test.dart --name "a generic T carrying a collection"`
  → `01:12 +1: All tests passed!`

The group also pins the fail-closed edge: an unencodable element
(`List<Object>` holding `Object()`) and a non-String-keyed `Map` both still
answer `ArgumentError`.

## Cycle 2 — the touched slice

- `cd zorphy && dart format lib/src/emission/boundary_codec_emitter.dart test/emission/boundary_codec_emitter_test.dart`
  → `Formatted 2 files (0 changed)`
- `cd zorphy && dart analyze --fatal-infos lib/src/emission/boundary_codec_emitter.dart test/emission/boundary_codec_emitter_test.dart`
  → `No issues found!`
- `cd zorphy && dart test -j 2 test/emission/generic_boundary_codec_test.dart test/generation/generic_boundary_codec_test.dart test/release/wire_capability_matrix_test.dart test/enterprise/wire_mode_and_max_depth_test.dart`
  → `02:42 +25: All tests passed!`

Full suite deferred to the merge gate.
