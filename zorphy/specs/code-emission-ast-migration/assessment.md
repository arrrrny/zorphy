# Chore Assessment: [CQ04] Migrate raw `Code(...)` string templates in `emission/**` to typed `code_builder` AST

- **Slug**: code-emission-ast-migration
- **Created**: 2026-12-30T14:30:00Z
- **Source**: arrrrny/zorphy#1580 (pasted issue body; work-order `chore`)
- **Verdict**: in scope
- **Size**: large

## Report (verbatim or summarized)

Issue #1580 (`[CQ04] Migrate raw Code(...) string templates in emission/** to
typed code_builder AST`, track `code-quality`, severity HIGH, repo
`arrrrny/zorphy`):

- **Affected Files**: `zorphy/lib/src/emission/`
- **Root Cause & Impact**: `zorphy/lib/src/emission/**` contains raw
  `Code(...)` string-interpolation templates bypassing `code_builder` AST
  safety — the direct root cause of `G06`, `G08`, `G09` (nullable `?` syntax
  bugs and `field.name` vs `wireName` drift).
- **Prescribed Implementation**: progressively replace high-risk `Code(...)`
  templates (starting with `boundary_codec_emitter/` and
  `json_pointer_emitter.dart`) with typed `code_builder`
  `Expression`/`Block` builders, and add a ratchet gate preventing new raw
  `Code(...)` interpolations.
- **Acceptance Criteria** (verbatim):
  1. All wire codec and JSON pointer emission paths build expressions via
     typed `code_builder` AST nodes.
  2. Raw `Code(...)` count in `zorphy/lib/src/emission/**` is measurably
     reduced and ratcheted in CI.

## Summary

Convert the string-interpolated `Code(...)` templates the boundary codec and
JSON-pointer emitters build their generated method bodies from into typed
`code_builder` expression/block nodes, so emitted structure is built by the AST
rather than spliced text, and add a CI ratchet that fails when the raw `Code(`
count in `zorphy/lib/src/emission/**` grows. This is a chore (refactor), not a
bug/feature: no user-facing behavior changes when done faithfully (the generated
source must stay byte-identical — the existing goldens/emission tests are the
oracle).

## Constitution Check

zorphy `AGENTS.md` (v3.0.0 constitution) rules that bind this chore:

- **Rule 1 — 100% `package:code_builder` emission, ZERO `StringBuffer` in
  code-emission paths.** The migration stays on `code_builder`; it does not
  introduce `StringBuffer` and does not regress the rule. (Pre-existing
  `StringBuffer` uses outside this chore's `Code(` scope are untouched — out of
  scope.)
- **Rule 9 — paired tests + same-PR `specs/*/tdd/cycle-log.md` RED record** for
  any `zorphy/lib/**` change (`scripts/tdd_artifact_gate.sh` gates it in CI).
  This chore adds `lib/` edits → owes a paired test and a cycle-log RED record.
- **Rule 6/7 — mutation scope**: the touched files are listed in
  `zorphy/mutation-scope.xml` (all of `boundary_codec_emitter/*` and
  `json_pointer_emitter_internal.dart`), so a line-scoped mutation check (or
  kill-verification) is owed for touched files.
- **Test-run slicing / long gates detached**: slices via `scripts/test_slices.sh`
  or explicit `dart test -j 2` (cap 2); long gates via `scripts/gate_detached.sh`
  + `zci`, never a foreground long call.
- No `.specify/constitution.md` exists; the zorphy `AGENTS.md` constitution is
  the authority.

## Affected Paths

Measured on clean `master` (working tree, `d2569b45`):

- `zorphy/lib/src/emission/json_pointer_emitter.dart` — 2 raw `Code(` (a
  string-literal field assignment; `m.body = Code(_body(...))` where `_body`
  builds a switch as a joined string). **Named; the clean proof-of-concept.**
- `zorphy/lib/src/emission/boundary_codec_emitter/*.dart` — 135 raw `Code(`:
  `decode_collections.dart` (40), `decode.dart` (40), `fromwire_body.dart` (28),
  `towire_body.dart` (9), `emit_stage.dart` (8 — mostly trivial default
  expressions), `read_field.dart` (7), `private_helpers.dart` (2),
  `helper_specs.dart` (1). **Named; the bulk.**
- Whole `zorphy/lib/src/emission/**` — 293 raw `Code(` total; 84 of them
  interpolated (the actual string-interpolation defect templates).
- `zorphy/test/emission/raw_code_ratchet_test.dart` — NEW ratchet gate.
- `zorphy/specs/<slug>/tdd/cycle-log.md` — NEW RED record (rule 9).

## Proposed Approach

**Preferred:**

1. **Ratchet gate (new test)** `zorphy/test/emission/raw_code_ratchet_test.dart`:
   - a named-file target — `json_pointer_emitter.dart` carries 0 raw `Code(` —
     and a global ratchet — total raw `Code(` in `lib/src/emission/**` <= a
     committed baseline that only ever decreases. Fails on any increase.
2. **Migrate `json_pointer_emitter.dart` fully to typed builders**: rewrite the
   string-building helpers (`_body`, `_rebuild`, `_subtypeRead`, `_subtypeWrite`)
   to construct the `switch`/closures/`ZorphyLens` nodes with code_builder, and
   type the string-literal field assignment. Target: 2 → 0 raw `Code(`.
3. **Migrate `boundary_codec_emitter/` templates that `code_builder` models** to
   typed `Expression`/`Block` builders (the expression/logic templates: fold
   calls, conditionals, invocations, literals, the loop/add blocks). Leave the
   irreducible **local variable declarations** as `Code(` — code_builder 4.13
   has **no typed local-declaration statement node** (verified: only
   `VariablePattern` exists, which is a pattern, not a statement) — and name
   that capability gap. Keep emitted output byte-identical (goldens are the
   oracle; run them after each file).
4. **Lower the ratchet baseline** to the post-migration count; the gate then
   enforces no-increase from the reduced level.

**Alternatives:**

- Full typed rewrite of every body including declarations → **blocked**: stock
  code_builder 4.13 cannot express a local-declaration statement, so declaration
  `Code(` is irreducible without a code_builder capability change (out of scope
  for a chore; would be a code_builder upstream issue). Hence expressions typed
  + declarations named, count measurably reduced, ratcheted.
- Do nothing but add the ratchet (no migration) → satisfies "ratcheted" but not
  "migrate … starting with" / acceptance 1; rejected.

**Paths likely to change:** `zorphy/lib/src/emission/json_pointer_emitter.dart`,
`zorphy/lib/src/emission/boundary_codec_emitter/{decode,decode_collections,fromwire_body,towire_body,emit_stage,read_field,private_helpers,helper_specs}.dart`,
NEW `zorphy/test/emission/raw_code_ratchet_test.dart`, NEW
`zorphy/specs/code-emission-ast-migration/tdd/cycle-log.md`.

**Verification to run:**

- Per file after migration: the file's emission test + the boundary/json_pointer
  goldens (`test/golden/boundary_codec_golden_test.dart`,
  `test/emission/json_pointer_emitter_test.dart`,
  `test/emission/boundary_codec_emitter/*`) green + byte-identical output;
  `dart format --output=none --set-exit-if-changed` on touched paths;
  `dart analyze --fatal-warnings` (package-wide).
- `scripts/check_test_pairing.sh` (new/changed `lib/` needs its paired test;
  baseline may only shrink) and `scripts/tdd_artifact_gate.sh` (cycle-log RED
  record).
- Line-scoped mutation check for touched mutation-scoped files (or kill
  verification), per `zorphy/mutation-scope.xml` test groups.
- The new ratchet test green; `dart test -j 2 <slice>` (cap 2).

## Risks & Considerations

- **Emitted-output drift**: rewriting bodies can change generated source even
  when semantics hold. Mitigation: goldens + existing emission tests are the
  oracle; run them after every file; revert any file that drifts.
- **code_builder declaration gap**: irreducible `Code(` local declarations cap
  the count reduction; named in the PR/issue rather than hidden.
- **Mutation scope**: touched files are mutation-scoped → a line-scoped sweep
  or kill-verification is owed; a surviving mutant on a changed branch must be
  fixed or the file reshaped, not excluded.
- **Scope discipline**: not the other 300 `Code(` outside `emission/**`, not the
  pre-existing `StringBuffer` uses, not the `json_pointer_emitter_internal.dart`
  (already 0 `Code(`).

## Open Questions

- [NEEDS CLARIFICATION: none blocking — the issue's own "progressively …
  starting with" + "measurably reduced" define this increment's done; the
  irreducible-declaration residual is a named capability gap, reported not hidden.]