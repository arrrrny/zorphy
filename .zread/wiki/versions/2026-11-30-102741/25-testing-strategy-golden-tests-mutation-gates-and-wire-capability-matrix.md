Zorphy's quality model rests on a single conviction: a code generator's output is only trustworthy if the *generator* is pinned, not the sample. Because every runtime class in a Zorphy project is emitted by `build_runner`, a defect in an emitter multiplies across every consumer, and a text-level `contains(...)` assertion cannot see it. The suite therefore separates **shape proofs** (golden tests over emitter output), **behavioral proofs** (compiled-and-executed generated code), and **adequacy proofs** (mutation testing at 100% kill), then binds them together with one cross-emitter contract table — the wire capability matrix. This page documents how those layers fit, what each one refuses to let through, and the exact commands that run them.

Sources: [entity_and_value_golden_test.dart](zorphy/test/golden/entity_and_value_golden_test.dart#L67-L116), [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L1-L29)

## The Four Layers and What Each One Proves

The architecture is a layered gate, not a flat test directory. Each layer answers a question the layer below cannot, and each has a distinct failure mode it is responsible for catching. The **proof layer** (`test/golden/`, `test/emission/`, `test/generation/`, `test/audit/`, `test/release/`) spawns processes — `dart compile exe`, `build_runner`, `dart analyze` — and is deliberately excluded from mutation because it is mutation-intractable. The **runtime scope** (`test/runtime/`) is spawn-free, sub-30-second, and is the only thing the mutation sweep measures.

```mermaid
graph TD
    A["Golden tests<br/>test/golden/ — emitter SHAPE"] --> D["Merge gate"]
    B["Emission + generation suites<br/>compiled &amp; executed output"] --> D
    C["Golden Matrix + structural guards<br/>test/audit/ — all 5 archetypes"] --> D
    E["Runtime scope<br/>test/runtime/ — spawn-free"] --> F["Mutation sweep<br/>mutation-scope.xml"]
    F --> G["100% kill gate<br/>scripts/mutation_gate.sh"]
    G --> D
    H["Wire capability matrix<br/>test/release/ — 3 paths x N kinds"] --> D
    I["TDD artifact gate<br/>RED evidence in cycle-log.md"] --> D
    D --> J["local_ci.sh / GitHub Actions"]
```

The dividing line between the two halves is not stylistic; it is a hard constraint enforced by a test. `mutation_scope_guard_test.dart` scans every file under `test/runtime/` for the tokens `Process.run`, `Process.start`, `Process.runSync`, `dart compile`, and `build_runner`, and asserts the count is exactly zero — a wall-clock budget of 30 seconds is additionally asserted, but only when the `CI` environment variable is set, so a developer's host load can never produce a false red.

Sources: [mutation_scope_guard_test.dart](zorphy/test/release/mutation_scope_guard_test.dart#L1-L43), [mutation_scope_guard_test.dart](zorphy/test/release/mutation_scope_guard_test.dart#L75-L110)

## Golden Tests: Pinning Emitter Shape, Then Compiling It

A golden test in Zorphy drives an emitter directly with a hand-built `ZorphyNodeIr` tree and asserts on the emitted source. The IR is constructed in the test rather than resolved from disk, because the interesting failures are in *classification and emission*, not in analyzer resolution. The `Notification` → `OrderNotification` / `PriceDropNotification` hierarchy recurs across `entity_and_value_golden_test.dart`, `boundary_codec_golden_test.dart`, `mock_data_golden_test.dart`, and `enum_wire_golden_test.dart`, which makes each emitter's output directly comparable against the others for the same input.

The critical refinement is that shape assertions alone were proven insufficient. The golden suite for the class emitter therefore ends its shape group with a **compile probe**: it writes the emitted source into a throwaway package that depends on the real `zorphy_annotation`, runs `dart pub get`, then `dart analyze --no-fatal-warnings lib/emitted.dart`, and returns the exit code. The file states the reason plainly — the emitter's real historical defects (an undefined `_sentinel`, a one-argument `Object.hash`) were all invisible to text checks.

| Assertion style | Catches | Blind to |
|---|---|---|
| `contains('sealed class X')` | Wrong base class, missing member | Undefined identifiers, arity errors |
| `dart analyze` on emitted output | Compile-time defects in generated code | Runtime behavior on corrupt input |
| Executed generated program | Decode/encode behavior, violations | Emitter-internal regressions already compiled out |
| Mutation sweep over runtime scope | Tests that assert shape, not behavior | Process-spawning proof layer |

Sources: [entity_and_value_golden_test.dart](zorphy/test/golden/entity_and_value_golden_test.dart#L67-L116), [entity_and_value_golden_test.dart](zorphy/test/golden/entity_and_value_golden_test.dart#L149-L168), [boundary_codec_golden_test.dart](zorphy/test/golden/boundary_codec_golden_test.dart#L1-L21)

Golden tests also carry the constitution's structural invariants, and they assert them against the *emitter's own source* rather than its output — because output could be clean while the emitter still hand-builds half a class. Comments are stripped first, since the documentation must use the word `StringBuffer` in order to state the rule. The companion audit generalizes this: `source_emitter_stringbuffer_audit_test.dart` derives the set of Dart-source emitters from the tree (`lib/src/emission/`, `lib/src/emitters/`, plus the CLI template generator, `entity_creator.dart`, and the MCP server) so a newly added emitter is gated the day it lands.

Sources: [entity_and_value_golden_test.dart](zorphy/test/golden/entity_and_value_golden_test.dart#L150-L167), [source_emitter_stringbuffer_audit_test.dart](zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart#L1-L21)

## The Golden Matrix: All Five Archetypes, Zero Timing

Issue #411 asked for a matrix that compiles and exercises every v3 archetype across generics, nullable-bounded generics, sealed unions with custom factories, self-referencing trees, and both `ZorphyWireMode` values. The implementation splits into two load-independent halves inside one launcher, `v3_golden_matrix_and_structural_guards_test.dart`. The first half is a static ban on `import 'dart:mirrors'` across `lib/`, matched as a directive (not as prose), which runs on a fresh checkout with no generation. The second runs `build_runner build --build-filter 'test/audit/**'` under a six-minute deadline, then spawns the probe under a two-minute deadline; a timeout kills the whole process tree and returns sentinel exit code `-1` so the assertion fails with captured output rather than hanging.

The fixtures are real annotated declarations — `$GMUser`, `$GMPoint`, `$GMShape`, `$GMLoadState`, `$GMSetAgeIntent`, `$GMBox<T>`, `$GMNullableBounded<T extends num?>`, `$GMNode` — and the shared part beside them is produced by the production pipeline, never hand-written. The probe imports that generated part and asserts each cell: wire round-trips per archetype, `GMShape.circle` stamping `kind == 'g_m_circle'` and dispatching back to `GMCircle`, a 100-level tree rejected at `maxDepth: 64` with a `max_depth_exceeded` violation, a 20 000-node chain failing to overflow `toWire`, and strict mode rejecting an additive key with `unknown_field` at `/futureField` while tolerant mode ignores it. Success is the literal sentinel `ALL GOLDEN MATRIX CHECKS GREEN` on stdout plus exit 0.

The deterministic-structural-guard half of the same design targets the wall-clock cost guards in `benchmark/`, whose 50 ns / 200 ns / 30 ms budgets flaked under host load and reported INCONCLUSIVE rather than red. `_structural_probe.dart` proves the same surfaces structurally: `ProductPatch.diff` carries exactly one op per changed field, `apply` of the empty patch returns the target by reference, and `resolvePath` is a `switch (pointer)` table with no `RegExp` and no reflective lookup.

Sources: [v3_golden_matrix_and_structural_guards_test.dart](zorphy/test/audit/v3_golden_matrix_and_structural_guards_test.dart#L1-L24), [v3_golden_matrix_and_structural_guards_test.dart](zorphy/test/audit/v3_golden_matrix_and_structural_guards_test.dart#L195-L251), [_golden_matrix_fixtures.dart](zorphy/test/audit/_golden_matrix_fixtures.dart#L1-L24), [_golden_matrix_probe.dart](zorphy/test/audit/_golden_matrix_probe.dart#L183-L258), [_structural_probe.dart](zorphy/test/audit/_structural_probe.dart#L1-L27)

## The Wire Capability Matrix: One Contract, Three Consumption Paths

The wire capability matrix is the repository's single most load-bearing test, and the only one promoted to a hard rule in the constitution. Its premise is that a field kind's wire behavior is defined **once** and enforced across all three consumption paths simultaneously: the boundary codec (`BoundaryCodecEmitter`), the patch envelope (`PolymorphicPatchEmitter` + `ZorphyPatchWire`), and the mock seeder (`MockFixtureEmitter`). The motivating defect was issue #215, where enum encode/decode landed on the patch path only — a single-path fix that would now mechanically fail a matrix row.

```mermaid
graph LR
    IR["Field kind<br/>recognizedWireKindKeys"] --> M["_matrix<br/>WireRow"]
    M --> B["boundary cell<br/>BoundaryCodecEmitter"]
    M --> P["patch cell<br/>PolymorphicPatchEmitter"]
    M --> S["seed cell<br/>MockFixtureEmitter"]
    B --> C1["generated check(...) program"]
    P --> C2["in-process patch checks"]
    S --> C3["generated seed program"]
    C1 --> G["COVERAGE set == Enforced kinds"]
    C2 --> G
    C3 --> G
    G --> R["merge blocked on drift"]
```

Each cell is a sealed `Cell`: either `Enforced(encode, jsonSurvives, decode)` or `Omitted(issue, reason)`. The `Enforced` fields are not documentation — `_assertionForEncode` and `_assertionForDecode` turn the contract strings into generated `check(...)` lines and **throw `StateError` at generation time** on an unrecognized value, so mutating a cell cannot silently degrade into "no assertion". Nineteen kinds are currently rowed, from `String`, `int`, `bool`, `double`, `num`, `DateTime`, `Duration`, `enum`, `Uint8List`, `Uri` through `nested entity`, `generic type param (T)`, `List<T>`, `Map<String, V>`, `Set<T>`, `Map<K, V> (non-String key)`, `scalar catch-all`, `List<enum>`, and `Map<String, enum>`.

| Mechanism | Implementation | Failure it prevents |
|---|---|---|
| Drift gate | `_assertMatrixComplete` diffs `_matrix` kinds against `recognizedWireKindKeys` both ways | A new field kind shipping without a row |
| Non-vacuity proof | One test drops `Set<T>` and asserts the gate throws naming it | A gate that silently always passes |
| Executable cells | Unknown `encode`/`decode` string throws during generation | A mutated cell becoming inert prose |
| Coverage equality | Each path emits a `COVERAGE` marker only after a real assertion | A new Enforced cell with no executed check |
| Named omissions | Every `Omitted` must carry a reason; enum-collection gaps must name `#313` | A silent divergence |

The recognized-kind set is itself derived, not hand-written: `recognizedWireKindKeys` is the union of `boundaryClassifiedKinds`, `patchClassifiedKinds`, and `seedClassifiedKinds` mapped to their `matrixKey`, and the test additionally asserts that this union equals the set of all `WireKind.values`. Coverage is then asserted as set equality against `_enforcedKinds(...)`, computed from the matrix rather than a second hand-written list. The file is explicit that the `contains(...)`-style output checks were demoted to a labelled *pre-check* (issue #396) so a reviewer can distinguish a precondition from the assertion that actually pins behavior.

Sources: [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L1-L29), [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L191-L200), [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L501-L633), [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L659-L700), [wire_kind.dart](zorphy/lib/src/emission/wire_kind.dart#L114-L118), [AGENTS.md](AGENTS.md#L85-L86)

## Mutation Gates: 100% Kill, Fail Closed

The TDD gate is only real if the mutation score is enforced rather than baselined. The sweep configuration is `zorphy/mutation-scope.xml`, which lists **nine** targets — three annotation runtime sources (`boundary.dart`, `equality.dart`, `intent.dart`, `lens.dart`) and five generator sources (`type_ref.dart`, `name_type.dart`, `emitter.dart`, `polymorphic_patch_emitter.dart`, `helpers.dart`) — and runs exactly one command: `dart test -j 2 test/runtime` from the `zorphy/` package directory. `mutation_test ^1.8.1` is a pinned dev dependency.

The gate itself is a standalone bash script, `scripts/mutation_gate.sh`, so CI and the Dart test exercise the *same* code path. Its logic is a sequence of fail-closed decisions:

```mermaid
flowchart TD
    A["diff base..head over zorphy/lib, zorphy_annotation/lib"] --> B{"any path outside<br/>SCOPE_EXCLUDES?"}
    B -- no --> P0["pass: no runtime-scope change"]
    B -- yes --> C{"report exists?"}
    C -- no --> F1["FAIL: gap, not assumption"]
    C -- yes --> D{"scope manifest lists files?"}
    D -- no --> F2["FAIL"]
    D -- yes --> E{"every scoped file present<br/>as classname= in report?"}
    E -- no --> F3["FAIL: incomplete report"]
    E -- yes --> G["sum tests / failures / errors<br/>across ALL testsuites"]
    G --> H{"tests > 0?"}
    H -- no --> F4["FAIL: empty report"]
    H -- yes --> I{"failures + errors == 0?"}
    I -- no --> F5["FAIL: survivors + blocked"]
    I -- yes --> P1["pass: 100% killed"]
```

Three details in that flow are load-bearing. First, the xunit arithmetic: `mutation_test` groups mutants by rule (`builtin.and`, `builtin.op.eq`, …) into one `<testsuite>` each, so the gate **sums across all suites** — reading only the first suite would understate the total. Within a suite, `failures` is `undetectedCount` (survivors) and `errors` is `blockedCount` (timeout + notCovered), so `failures + errors` is the not-killed count and a killed mutant contributes to neither. Second, the scope manifest is cross-checked: every `<file>` in `mutation-scope.xml` must appear as `classname="…"` in the report **or** the HTML report must record `0 / 0` mutants for that file (the zero-mutant completeness fallback), so a report that quietly omits a scoped source fails. Third, exclusion is by *declared scope*, not convenience — `generation/` and `parser/` are wholly excluded as intractable, while `emission/` is excluded only by naming the specific intractable codegen emitters, because `emitter.dart` and `polymorphic_patch_emitter.dart` are runtime-covered and must stay gated.

Sources: [mutation-scope.xml](zorphy/mutation-scope.xml#L1-L39), [mutation_gate.sh](scripts/mutation_gate.sh#L1-L28), [mutation_gate.sh](scripts/mutation_gate.sh#L67-L97), [mutation_gate.sh](scripts/mutation_gate.sh#L122-L211), [pubspec.yaml](zorphy/pubspec.yaml#L31-L38)

The gate's own behavior is pinned by `mutation_gate_test.dart`, which builds a throwaway git repo per test and commits a synthetic xunit report in the tool's real two-suite shape. The cases enumerate the entire verdict table: a runtime-scope change with a 100% report passes; a survivor (recorded in `failures`) fails and the output must name "undetected"; a timeout (recorded in `errors`) fails; a missing report fails closed; a 100% report that omits a scoped file fails naming that file; a proof-layer-only change is exempt; an in-scope `emission/emitter.dart` change is **not** exempt; and a test-only change is exempt. Mirroring the real schema is what makes a future verdict inversion turn this suite red.

Sources: [mutation_gate_test.dart](zorphy/test/release/mutation_gate_test.dart#L54-L84), [mutation_gate_test.dart](zorphy/test/release/mutation_gate_test.dart#L136-L303)

## Reaching 100%: The All-File Rollout and the RED Record

The scope is deliberately narrow today, and the plan says so: `specs/440-all-file-mutation-coverage/plan.md` states that the current diff-triggered gate excluding most parser/emission sources is "a temporary rollout state, not the all-file definition of done," and defines completion as every handwritten production Dart file in all three packages at zero undetected, timeout, and not-covered mutants, with no file hidden by a scope exclusion or equivalent-mutant allowlist. The backlog is tiered P0 through P5 — runtime trust boundaries first, then parser/IR, emitters, merge/migration, CLI/MCP, and finally the migrator package.

The unit of work is one production file per PR, and the evidence artifact is `specs/<feature>/tdd/cycle-log.md`. A representative log records the RED baseline sweep (16 mutants, 11 undetected, 68.75%), the GREEN addition of evaluated runtime assertions, the final sweep (16/16, quality rating A), and the no-regression runs. The `tdd_artifact_gate.sh` script mechanically enforces that a PR touching `zorphy/lib/**` or `zorphy_annotation/lib/**` adds a cycle-log entry in the *same* PR whose **added lines** contain the `**RED evidence` marker, a `dart test` / `flutter test` command, *and* failure output matching a failing-count pattern — a title-only edit of a pre-existing log, or a log recording only a successful command, is rejected.

The naming convention that emerged from this work is the `*_evaluated_test.dart` file: a spawn-free test in `test/runtime/` that asserts real behavior (exact canonical JSON vectors, known SHA-256 digests, rejection messages) rather than shape, with comments naming the mutant each assertion kills.

Sources: [plan.md](specs/440-all-file-mutation-coverage/plan.md#L1-L45), [cycle-log.md](specs/442-intent-mutation-coverage/tdd/cycle-log.md#L1-L50), [tdd_artifact_gate.sh](scripts/tdd_artifact_gate.sh#L84-L137), [helpers_evaluated_test.dart](zorphy/test/runtime/helpers_evaluated_test.dart#L1-L30)

## Behavioral Proofs Beyond the Matrix

Three further techniques cover behavior that no shape assertion can reach. **Property tests** exercise the patch algebra laws over deterministic randomized transitions — identity, zero-copy, diff/apply, composition `(a.compose(b)).apply(x) == b.apply(a.apply(x))`, associativity, invertibility, and burst coalescing — against the generated `PatchProbePatch` fixture. **Fuzz fixtures** assert that 100% of a generated `corruptMaps()` set returns `BoundaryErr` from `fromWire`, with exact `FieldViolation.path` metadata, including `missing_discriminator` and `unknown_discriminator` cases. **Enterprise-scope runtime tests** compose the emitter's real output into a tiny program and run it to prove `ZorphyWireMode` tolerant/strict behavior and the `maxDepth` guard in both directions, including that a recursive generic codec cannot reset the guard.

A shared provisioning helper closes the fresh-clone gap: e2e suites read the real `build_runner` output at `example/lib/v3_archetypes/v3_archetypes.zorphy.dart`, which is gitignored, so `provisionExampleFixture()` builds it on first use under an exclusive lock on a shared temp file, with the existence check repeated under the lock so only the first waiter builds.

Sources: [patch_algebra_property_test.dart](zorphy/test/runtime/patch_algebra_property_test.dart#L1-L16), [wire_fixtures_fuzz_test.dart](zorphy/test/generation/wire_fixtures_fuzz_test.dart#L1-L11), [wire_mode_and_max_depth_test.dart](zorphy/test/enterprise/wire_mode_and_max_depth_test.dart#L1-L21), [provision_example_fixture.dart](zorphy/test/support/provision_example_fixture.dart#L1-L16)

## Running the Gate

CI wires the mutation gate twice: `ci.yaml`'s `mutation_gate` job regenerates the report from `mutation-scope.xml` and runs the script against `origin/<base_ref>..HEAD`, while `dart.yml`'s push twin diffs `github.event.before..github.sha` with a fallback to `HEAD~1..HEAD` when no usable before-SHA exists. The `prepare` job pre-builds the audit fixtures with `--build-filter 'test/audit/**'` **before** the example build, because a `build_runner` run at the `zorphy/` root cleans nested `example/` outputs; the analyze and test jobs then restore that artifact rather than regenerating.

Locally, the equivalent commands are:

```bash
# Run the sweep from zorphy/, then write the commit marker beside the report.
(cd zorphy && dart run mutation_test -f all -o mutation-out mutation-scope.xml)
git rev-parse HEAD > zorphy/mutation-out/mutation-run.head

# Run the gate from the repository root.
bash scripts/mutation_gate.sh --base <base> --head HEAD \
  --report zorphy/mutation-out/mutation-test.xunit.xml

# Run these from the repository root. Omit --job to run every job in the selected workflow.
./scripts/local_ci.sh --plan
./scripts/local_ci.sh
./scripts/local_ci.sh --job test   # runs only the test job
```

`local_ci.sh` deliberately does not duplicate the workflow: it parses `.github/workflows/*` at run time, selects the workflow matching the simulated event, and executes its jobs and steps in order, skipping steps that need GitHub context and printing the reason rather than guessing a value.

Sources: [ci.yaml](.github/workflows/ci.yaml#L44-L78), [ci.yaml](.github/workflows/ci.yaml#L107-L147), [dart.yml](.github/workflows/dart.yml#L103-L146), [local_ci.sh](scripts/local_ci.sh#L1-L12)

## Test Map and Change Checklist

| Directory | Layer | Spawns processes | In mutation scope |
|---|---|---|---|
| `test/golden/` | Emitter shape + compile probe | Yes (`dart analyze`) | No |
| `test/emission/`, `test/generation/` | Compiled & executed output | Yes (`build_runner`) | No |
| `test/audit/` | Golden Matrix, structural guards, source audits | Yes | No |
| `test/release/` | Gate self-tests, wire capability matrix | Yes | No |
| `test/runtime/` | Evaluated behavior, patch algebra | **No (hard `== 0`)** | **Yes** |
| `test/cli/`, `test/migration/`, `test/plugin/` | Tooling surfaces | Mixed | No |

When you change behavior, the order is fixed by the gates. A **new field kind** must add its full `WireRow` — boundary, patch, and seed cells — before the emitter that classifies it merges, or the drift gate fails. A **runtime-scope lib change** must carry a regenerated report killing 100% of scoped mutants, with every file in `mutation-scope.xml` present in the report. A **behavior fix on one path** must land on all affected paths in the same PR, since the matrix's coverage equality will otherwise fail. Any **lib change** needs a RED record added in the same PR. And a **new emitter** is gated automatically, because the StringBuffer audit derives its file set from the tree.

Sources: [wire_capability_matrix_test.dart](zorphy/test/release/wire_capability_matrix_test.dart#L530-L552), [mutation_gate.sh](scripts/mutation_gate.sh#L148-L160), [AGENTS.md](AGENTS.md#L85-L86), [source_emitter_stringbuffer_audit_test.dart](zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart#L1-L14)

## Where to Go Next

The gates described here are invoked by, and only make sense alongside, the release automation that runs them: read [Monorepo Release Automation and CI Integrity Gates](26-monorepo-release-automation-and-ci-integrity-gates) for the publish-time gate chain, the version-lock rule, and the stacked-PR integrity checks. For the surfaces the matrix pins, the authoritative references are [Trust-Boundary Wire Codecs and ZorphyBoundaryResult](13-trust-boundary-wire-codecs-and-zorphyboundaryresult) and [The Nested Patch Algebra: Diff, Apply, Compose, Invert, and Three-Way Sync](12-the-nested-patch-algebra-diff-apply-compose-invert-and-three-way-sync). To understand why the proof layer spawns processes at all, start from [The Build Pipeline: From Analyzer Elements to Colocated Shared Parts](7-the-build-pipeline-from-analyzer-elements-to-colocated-shared-parts) and then [Code Builder Emission and Archetype Composition](10-code-builder-emission-and-archetype-composition).