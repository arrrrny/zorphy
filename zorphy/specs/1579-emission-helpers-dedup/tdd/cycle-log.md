# TDD Cycle Log — Issue #1579 (deduplicate `_setSortComparator` / `_fallbackForEnumType`)

Extracts the two duplicated emission helpers into one shared library,
`zorphy/lib/src/emission/wire_emission_helpers.dart`, and rewires the boundary
codec emitter and the polymorphic patch emitter to it. Behaviour-preserving:
the emitted wire form is byte-identical (each helper's rule is unchanged; only
its home moves from a per-emitter private copy to the shared module). The
canonical helper did not exist before this change, so the RED is the new paired
test failing to load against the un-extracted tree.

---

## Cycle 1 — RED: the shared helper test cannot load before the extraction

**Test-first step.** `zorphy/test/emission/wire_emission_helpers_test.dart` was
committed first, importing the not-yet-existing
`lib/src/emission/wire_emission_helpers.dart`. It pins the canonical rules both
emitters must produce: the sort decision matrix (enum/`''`, the exact `bool`
comparator, the six orderable primitives, five non-sortable types → null, and
nullable-precedence so a nullable enum does not sort) and the fallback matcher
(null / no-dot / complete-identity / prefixed-vs-local both ways / multi-dot
`lastIndexOf` / leading-dot boundary / one-`?` strip / and that the helper does
NOT strip the v3 `$` prefix — the boundary keeps that `_strip` at its call site,
the patch path carries concrete types and must not gain a `$` strip).

**RED evidence (commands run):**

- `cd zorphy && dart test -j 2 test/emission/wire_emission_helpers_test.dart`
  → `00:00 +0 -1: loading test/emission/wire_emission_helpers_test.dart [E]`
  `Failed to load ...: Error: Error when reading 'lib/src/emission/wire_emission_helpers.dart': No such file or directory`
  `Method not found: 'setSortComparator'` (exit 255 — the canonical helper did
  not exist yet).

## Cycle 2 — GREEN: helper implemented, both emitters rewired, existing suites unchanged

**Implementation.** Added `wire_emission_helpers.dart`
(`setSortComparator`, `enumFallbackFor`). Rewired the call sites in
`boundary_codec_emitter/encode.dart`, `boundary_codec_emitter/decode_collections.dart`,
`boundary_codec_emitter/decode.dart`,
`polymorphic_patch_emitter/wire_stage_encode.dart` and
`polymorphic_patch_emitter/method_helpers.dart` to the shared helpers and
removed the four private copies. Declared the new file in `mutation-scope.xml`.
The boundary passes its existing `_strip(...)` (preserving the v3 `$` handling);
the patch passes its concrete (already `$`-free) type unchanged, so the patch
path gains no `$` behaviour change.

**GREEN evidence (commands run):**

- `cd zorphy && dart test -j 2 test/emission/wire_emission_helpers_test.dart`
  → `00:00 +14: All tests passed!` (14/14).
- `cd zorphy && dart test -j 2 test/emission/wire_emission_helpers_test.dart \
    test/emission/boundary_codec_emitter/ test/emission/polymorphic_patch_emitter/ \
    test/emission/boundary_codec_emitter_test.dart \
    test/emission/polymorphic_patch_emitter_test.dart`
  → `01:30 +118: All tests passed!` (every pre-existing emitter test green —
  the dedup changed no emitted output).
- `cd zorphy && dart analyze --fatal-warnings <touched files>` → `No issues found!`
  (exit 0). Repo-wide `dart analyze --fatal-warnings` is red only on the
  pre-existing `test/audit/_golden_matrix_probe.dart` (undefined
  `GMNode`/`GMBox`/`GMSetAgeIntent` scratch probe), untouched by this PR.

**Mutation (branch-coverage, per the brief's scoped-check alternative):** every
branch of both new helpers is asserted by the paired test — nullable-precedence
(`Status?` with `isEnum` → null, so the nullability check precedes the enum
check), the `bool` comparator string exactly, all six orderable primitives, five
non-sortable types (`Uri`/`MyNode`/`T`/`Object`/`Uint8List` → null), and for
the fallback: null, no-dot, complete-identity match, prefixed-match, both
mismatch directions, multi-dot `lastIndexOf`, leading-dot (`memberDot == 0` →
null), one-`?` strip, and the no-`$`-strip contract (the boundary's `$` strip
stays at its `_strip` call site). The modified emitter files contain no changed
logic (call rewires and the removal of the now-duplicated private copies whose
rules moved intact into the tested helper), and their behaviour is pinned by the
green existing suites above.