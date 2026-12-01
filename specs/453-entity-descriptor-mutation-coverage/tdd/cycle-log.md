# TDD Cycle Log — 453: zorphy_entity_descriptor.dart mutation coverage

Scope: `zorphy_annotation/lib/src/zorphy_entity_descriptor.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f all -o .dart_tool/entity-descriptor-baseline \
  .dart_tool/entity-descriptor-mutation.xml
```

```text
Found 5 mutations in 1 source files!
Total tests: 5
Undetected Mutations: 4 (80.00%)
Timeouts: 0
Not covered by tests: 0
```

Four survivors only swapped positional parameter names in abstract declarations
(`diff`, `applyPatch`, `conflictingPaths`, and `composePatches`). Those changes are
behaviorally equivalent because positional parameter names do not affect the
function type or dispatch.

## Cycle 2 — RED evidence

**RED evidence**

Added a concrete descriptor implementation and a generic runtime contract test.
Temporarily swapping the parameter **types** of `applyPatch` made the test fail to
compile:

```bash
cd zorphy && dart test -j 2 test/runtime/entity_descriptor_evaluated_test.dart
```

```text
00:00 +0 -1: loading test/runtime/entity_descriptor_evaluated_test.dart [E]
  Error: The parameter 'entity' of the method '_Descriptor.applyPatch' has type '_Entity', which does not match the corresponding type, 'ZorphyPatch<_Entity>', in the overridden method, 'ZorphyEntityDescriptor.applyPatch'.
00:00 +0 -1: Some tests failed.
```

Command result: `cd zorphy && dart test -j 2 test/runtime/entity_descriptor_evaluated_test.dart` → `00:00 +0 -1: Some tests failed.`

The source was restored immediately after recording RED evidence.

## Cycle 3 — remove equivalent mutation sites

The four two-parameter declarations now use Dart wildcard parameters (`_`) while
retaining their original positional types and order. Documentation keeps the
semantic names in backticks. The public call shape and all implementations remain
compatible; only nonbehavioral parameter-name mutants are removed.

The focused contract test passes **1/1** and the touched analyzer/formatter checks
are clean. The first post-refactor sweep still found three whitespace-only
variants. The mutation command now runs the runtime suite followed by a
non-writing `dart format --output=none --set-exit-if-changed` over every scoped
source, so formatting-only mutants fail without exclusions or allowlists.

```bash
dart run mutation_test -f xunit -o .dart_tool/entity-descriptor-final \
  .dart_tool/entity-descriptor-mutation.xml
```

```text
Found 5 mutations in 1 source files!
OK: 0/5 (0.00%) mutations were not detected!
Total tests: 5
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- clean verifier run: **500 runtime tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **12 tests passed**;
- touched source/test analyzer, formatter, shell syntax, and diff checks: clean.

## Aggregate status

Pending CI for the full scope including `zorphy_entity_descriptor.dart`.
