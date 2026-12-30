# TDD Cycle Log — 1669: retire the 3.7.0 fallbacks, raise the floor to 4.0.0

Scope: `zorphy_annotation/lib/src/archetype_bases.dart` (the
`ZorphyIntentDigestCall.intentDigest` and `ZorphyPolymorphicWire.toWire`
extensions and their `// ignore: avoid_dynamic_calls` suppressions), its
mirrored pair `zorphy_annotation/test/archetype_bases_test.dart`, the pinned
integration `zorphy_annotation/test/legacy_part_compat_test.dart`, and the
release-gate consumer `scripts/check_lockstep_consumer.sh`. Plus the 4.0.0
version bump (3 packages) and the generated-part floor decision (3.8.1).

The behavior changed: a 3.7.0-shaped part (instance method present, no
capability interface) is PRE-FLOOR under the 4.0.0 contract and must throw a
named `UnsupportedError` instead of being silently served by a dynamic member
lookup. Supported (capability-declaring) parts keep answering and propagating
internal failures.

## Cycle 1 — RED: the 3.7.0-shaped fixtures still get silently served

**RED evidence**

- Command: `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart test/legacy_part_compat_test.dart`
- Result: `00:00 +11 -10: Some tests failed.` (10 failures, on the unfixed lib before any `lib/` edit)

Failing on the unfixed lib (the dynamic fallbacks still present), before any
`lib/` edit:

- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart test/legacy_part_compat_test.dart`
  → `00:00 +11 -10: Some tests failed.` (10 failures)

Representative RED output:

```
Expected: throws <Instance of 'UnsupportedError'> with `message`: (contains 'generated before zorphy 3.8.1' and contains 'regenerate its .zorphy.dart part')
  Which: threw UnsupportedError:<... _LegacyPart was generated before zorphy 3.7.0 and has no wire form; ...>
         which does not contain 'generated before zorphy 3.8.1'
...
Expected: throws <Instance of 'UnsupportedError'> ...
  Which: is not an instance of 'UnsupportedError'      # _WireFrom370 / _IntentFrom370: still SERVED by the dynamic fallback
```

The `is not an instance of 'UnsupportedError'` cases are the target defect:
the 3.7.0-shaped parts were being silently served (the dynamic path this chore
retires). The message-wording cases fail because the error still named 3.7.0
instead of the 3.8.1 floor. The supported-shape guards (bounded forwards depth,
unbounded-wire answers, supported internal failures propagate) pass — they pin
the path that must not regress.

## Cycle 2 — GREEN: static capability dispatch, no dynamic, floor 3.8.1

`lib/src/archetype_bases.dart`: both extensions now dispatch on a static
capability check and invoke the interface member through an explicit cast
(`this` is not promotable in an extension; a promoted alias binds back to the
extension and recurses). Pre-floor parts throw a named `UnsupportedError` naming
the 3.8.1 floor and the regeneration path. No `dynamic`, no
`// ignore: avoid_dynamic_calls`; `avoid_dynamic_calls` stays enabled.

- `cd zorphy_annotation && dart test -j 2 test/archetype_bases_test.dart test/legacy_part_compat_test.dart`
  → `00:00 +21: All tests passed!`
- `cd zorphy_annotation && dart analyze --fatal-infos` → `No issues found!`
- `bash scripts/check_lockstep_consumer.sh` → `OK: a fresh consumer resolves and compiles against zorphy_annotation` (with the new 3.7.0-shaped throw pins)
- zorphy slice (extensions on modern parts, 6 files, `-j 2`): `01:53 +69: All tests passed!`
- Full `zorphy_annotation` suite (test_slices, 6-file chunks, `-j 2`): 27 passed; the single failure is `test/benchmark/cost_guards_test.dart` Guard 2 — a timing threshold (no-op patch identity p50 61ns vs 50ns budget) in patch code this change does not touch, and it fails on the pristine base commit `fa1c7a7b` too (pre-existing, shared-host load). Not a regression.
