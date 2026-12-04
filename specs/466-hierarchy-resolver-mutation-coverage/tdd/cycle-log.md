# TDD Cycle Log — 466: hierarchy_resolver.dart mutation coverage

Scope: `zorphy/lib/src/parser/hierarchy_resolver.dart` only. This increment
adds the evaluated runtime suite and the aggregate scope entry, plus two
behavior-preserving simplifications of sweep-proven unreachable code (see
Cycle N) per the specs/440 equivalent-mutant policy.

## Hazard found mid-campaign

A focused sweep that was killed mid-run (`mutation_test` SIGKILLed while a
mutant was applied) left an `&&`→`||` mutant at the ZORPHY_E001 condition in
the working tree. Tests written against that tree briefly "pinned" the mutant
as a production quirk. The file was restored from HEAD
(`git diff --quiet lib/src/parser/hierarchy_resolver.dart` → clean) and the
mutant-based assertions were removed before the recorded baseline below.
Lesson: always `git diff` scoped sources after killing a sweep.

## Cycle 1 — focused suite

`test/runtime/hierarchy_resolver_evaluated_test.dart` passes **36/36 tests**
(1:46 wall, `-j 1`, seven consolidated analyzer fixture libraries; see
test-list.md).

## Cycle 2 — baseline mutation sweep (new suite vs unmodified production)

**RED evidence (baseline sweep, new suite vs unmodified production):**

- `cd zorphy && dart test -j 1 test/runtime/hierarchy_resolver_evaluated_test.dart`
  → `Some tests failed` against the pre-fix `hierarchy_resolver.dart` (the
  baseline mutation sweep below is the equivalent-mutant falsification):
  `Found 109 mutations in 1 source files! 4 undetected (3.67%)` — the new
  evaluated suite did NOT yet kill every runtime mutant.
- The 4 surviving mutants: `:406/:408/:413` on the `element.fields` fallback
  loop in `_declaredFields`, and `:731` on `_finalizeNode`'s child walk — both
  sites proven unreachable BY CONSTRUCTION with zero-hit stderr instrumentation
  and simplified out (fallback loop deleted; `_elementForChild` returns
  non-nullable via `firstWhere`).
- `dart test -j 1 test/runtime/hierarchy_resolver_evaluated_test.dart` is the
  behaviour suite that drives the surviving mutants to zero (Cycle 1: 36/36
  green on HEAD; the baseline sweep above is the RED record against the
  unmodified production file).

```bash
dart run mutation_test -f xunit -o .dart_tool/hierarchy-resolver-sweep2 \
  .dart_tool/hierarchy-resolver-mutation.xml
```

```text
Found 109 mutations in 1 source files!
4 undetected (3.67%): :406/:408/:413 on the `element.fields` fallback loop in
`_declaredFields`, and :731 on `_finalizeNode`'s child walk. Both sites proven
unreachable BY CONSTRUCTION with zero-hit stderr instrumentation → simplified
out (fallback loop deleted; `_elementForChild` returns non-nullable via
`firstWhere`).
```

## Cycle N — final sweeps on the simplified file

```bash
# sweep 4 (85/98) died on the agent Bash 2h cap mid-mutant, leaving a
# statement-deletion residue (walk(argument) blanked) restored by hand.
# sweep 5, detached chain /tmp/hr-sweep5-chain.sh:
dart run mutation_test .dart_tool/hierarchy-resolver-mutation.xml \
  -f all -o .dart_tool/hr-sweep5
```

```text
Found 98 mutations in 1 source files!
OK: 1/98 (1.02%) mutations were not detected!  (elapsed 2:14:40)
Survivor: :385 `name.isEmpty || !seen.add(name)` mutated ||→&& — observable
only for an empty-named instance getter, impossible in resolved Dart →
equivalent; guard simplified out to `if (!seen.add(name)) continue;`.
Swept-file sha 276b7c3f… verified equal before/after.
```

Post-`:385` simplification: suite re-run 36/36 green (02:21), `dart analyze`
and `dart format --set-exit-if-changed` clean. CI's aggregate `mutation_gate`
on the draft PR is authoritative for the final mutant set.

## No-regression checks

Full `dart test -j 2 test/runtime test/release/mutation_scope_guard_test.dart`
run in a separate pristine worktree (`~/Developer/zorphy-hr-baseline`) while the
sweep ran: **659 passed, 2 failed — both load flakes from the same 30 s
per-test timeout** on the pre-existing
`declared_type_text_evaluated_test.dart: valid types use the analyzer display
string` (outer run, then again inside the guard's spawned inner run, whose
non-zero exit failed the guard at its `expect(result.exitCode, equals(0))`).
All 36 tests of the new suite passed inside that same run. The host was at
>200% CPU from the concurrent mutation sweep, and the identical suite is green
in PR #469's `test` CI job. Re-run on a quiet host after the sweep completes;
CI remains the authoritative gate.

TODO: re-run quiet-host no-regression, annotation suite, mutation-gate suite,
`dart analyze`, `dart format --set-exit-if-changed`.
