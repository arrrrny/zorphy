# TDD Cycle Log — 560: no dead `toWire` dispatch body on a sealed union root

Scope: `zorphy/lib/src/emission/boundary_codec_emitter.dart`,
`zorphy/test/emission/sealed_union_root_to_wire_test.dart`.

`BoundaryCodecEmitter.toWire` unconditionally set `m.body` to either the leaf
body or `_dispatchToWireBody(node)`. For a `sealed` union root whose every
concrete leaf overrides `toWire`, dynamic dispatch always selects a leaf
implementation, so the root's `final value = this; …` dispatch body is
unreachable dead code. That dead body left a permanent mutation-coverage gap —
an unkillable `maxDepth = 64` mutant at the root (the `64 -> -64` mutant
survives every test, because the default can never be read). Downstream
zuraffa_core ZFC-017 had to exclude it with a body-anchored regex workaround.

The fix emits an **abstract** `toWire` declaration (no body) when the node is a
sealed union root (`isUnion && isSealedRoot && !isConcreteLeaf`). The concrete
leaves keep their fully-mutable `maxDepth = 64` bodies, so the leaf signatures
stay under live mutation. No behaviour change for any non-union node or any
concrete leaf.

## Cycle 1 — RED: the dead dispatch body is present on the sealed union root

The new behavioral test
`test/emission/sealed_union_root_to_wire_test.dart` encodes the contract (the
sealed union root emits an abstract `toWire` with no dispatch body, while a
concrete leaf keeps its concrete body). Run against the base (unfixed)
`boundary_codec_emitter.dart`, the root still emits the dead
`final value = this; …` body and the assertion fails.

**RED evidence (command run, output excerpted):**

```bash
dart test -j 2 test/emission/sealed_union_root_to_wire_test.dart
```

  → `00:00 +1 -1: Some tests failed.` against the base (unfixed) emitter — the
root `toWire` still carries the unreachable dispatch body:

```text
00:00 +0 -1: #560 sealed union root — no dead toWire body the root toWire is abstract (no dispatch body) [E]
  Expected: not contains 'finalvalue=this;'
    Actual: 'Map<String,Object?>toWire({intdepth=0,intmaxDepth=64}){finalvalue=this;if(valueisNetworkFailure)returnvalue.toWire(depth:depth,maxDepth:maxDepth);if(valueisTimeout)returnvalue.toWire(depth:depth,maxDepth:maxDepth);return<String,Object?>{'kind':'$runtimeType'};}'
  the sealed union root must not emit a dead dispatch body

00:00 +1 -1: Some tests failed.
```

## GREEN: the root `toWire` is abstract, the leaf body stays concrete

After the `BoundaryCodecEmitter.toWire` change (skip `m.body` for a sealed
union root), the same command passes:

**GREEN evidence:**

```bash
dart test -j 2 test/emission/sealed_union_root_to_wire_test.dart
```

  → `00:00 +2: All tests passed!`

The impacted emission/codec/union/generation slice stays green, including the
e2e build_runner smoke that compiles generated union output (proving the
abstract root `toWire` typechecks); the full suite is certified by the merge
gate.