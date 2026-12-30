# Chore Assessment: Eliminate redundant `_validatePartDirective` file re-read after AST resolution

- **Slug**: part-directive-ast-reuse
- **Created**: 2026-12-30T00:00:00Z
- **Source**: pasted text — arrrrny/zorphy issue #1587 (`[CQ11] Eliminate redundant _validatePartDirective file re-read after AST throw`), label `chore`, public repo
- **Verdict**: in scope
- **Size**: small

## Report (verbatim or summarized)

Issue #1587 asks for one acceptance item: `_validatePartDirective` no longer
performs redundant disk I/O after AST resolution. The issue's "Affected Files"
cite `zorphy/lib/src/shared_part_builder/builder_core.dart:320` and
`builder_core_support.dart:277-298` — **those paths are stale**: `builder_core.dart`
no longer exists (it was split into `builder_core_build.dart` /
`builder_core_graph.dart` / `builder_core_support.dart`), and
`builder_core_support.dart` is 22 lines, not 277-298. The finding path is
stale against current `master` (`d2569b45`, @ 3.11.8).

The live equivalent is `zorphy/lib/src/shared_part_builder/builder_core_build.dart`:
- `_build` resolves the input AST via `buildStep.resolver.compilationUnitFor`
  (line ~199), computes `expectedPartUri`, and runs a strict AST-based check
  that **throws** `InvalidGenerationSourceError` when the library does not
  declare the part (lines ~196-226).
- It then calls `_validatePartDirective(buildStep, outputId)` (line ~259), which
  **re-reads the source from disk** via `buildStep.readAsString(buildStep.inputId)`
  (line ~276) and regex-matches the part directive — a redundant disk read after
  the AST has already been resolved and (when inspectable) already verified.

A separate, unrelated `_validatePartDirective(CompilationUnit, ...)` exists in
`zorphy/lib/validator.dart:485`; it is AST-based and does **not** re-read — it is
not the target.

## Summary

This is a code-quality chore, not a bug or feature: remove the redundant disk
re-read in the shared-part build extension's `_validatePartDirective` by
reusing the already-parsed `CompilationUnit` (AST directives) when it is
available, keeping the source-read fallback only for resolvers that cannot
expose the AST. Blast radius is one private helper + its single call site in
the `zorphy` package; no public API change.

## Constitution Check

zorphy's `AGENTS.md` (v3.0.0) principles honored: no generated-file edits
(`builder_core_build.dart` is hand-written lib source, not a `*.zorphy.dart`
part); the analyzer-14 / package conventions are untouched; no new runtime
dependencies; the `part`-directive guard's behavior is preserved (strict throw
when AST is inspectable, warning-only fallback when it is not). The change is
inside the `zorphy` package's `lib/src/`, consistent with the monorepo layout.

## Affected Paths

- `zorphy/lib/src/shared_part_builder/builder_core_build.dart:259` (call site),
  `:269-290` (`_validatePartDirective`, the redundant `readAsString`) — the fix lands here.
- `zorphy/test/shared_part_builder/builder_core_build_test.dart` — new red/green
  regression proving the input is not re-read via `readAsString` when the AST is available.
- `.specify/chores/part-directive-ast-reuse/assessment.md` — this planning artifact (repo convention).

## Proposed Approach

**Preferred**: Hoist the already-obtained `CompilationUnit` out of the
`compilationUnitFor` try-block in `_build` and pass it (with the input URI and
expected part URI) into `_validatePartDirective`. When the AST is present, the
helper validates the part directive **from the AST directives** (same resolved-
URI rule the strict throw already uses) and returns without any disk read; the
strict throw above already guarantees a missing part fails the build, so the
warning is redundant on that path. When no AST is available (a resolver stub
that cannot expose the compilation unit), keep the existing `readAsString` +
regex fallback so the warning still works there. Net: zero `readAsString` on
the input in the AST-available case, identical behavior otherwise.

**Alternatives**:
- Fold the warning into the existing `compilationUnitFor` block and drop the
  separate call — less code, but the no-AST fallback path needs the read anyway
  and the two guards get tangled. Rejected: the current two-guard structure is
  clear and the fallback is load-bearing for harness stubs.
- Delete `_validatePartDirective` entirely and rely on the strict throw — would
  drop the warning for non-inspectable resolvers and change the harness contract.
  Rejected: the fallback warning is observable behavior.

**Paths likely to change**:
- `zorphy/lib/src/shared_part_builder/builder_core_build.dart`

**Verification to run**:
- New regression test: build a fixture that declares the part with a resolver
  that exposes the AST, counting `readAsString(inputId)` calls — must be **0**
  after the fix (was **1** before: the red phase).
- `dart test` on `test/shared_part_builder/builder_core_build_test.dart` and the
  `validator.dart` part-directive test (slices only — never the full suite).
- `dart analyze --fatal-warnings` package-wide (catches broken callers).
- `dart format --output=none --set-exit-if-changed` on touched paths.

## Risks & Considerations

- The no-AST fallback must keep working (harness stubs where
  `compilationUnitFor` is unsupported) — the fallback is preserved verbatim.
- The AST-based warning uses the same resolved-URI rule as the strict throw, so
  its behavior is consistent, not looser.
- The finding's cited line numbers are stale; the PR body must state the current
  file/lines so the reviewer does not look for a deleted `builder_core.dart`.

## Open Questions

- [NEEDS CLARIFICATION: none blocking — the single acceptance item is
  unambiguous; the stale path is noted above rather than blocking.]
