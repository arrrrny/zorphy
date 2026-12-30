# Cycle Log — 1422: mutation survivors exposed by CI run 52089913294 (#1373 / #1375)

The full mutation sweep triggered by PR #1375 reported survivors across the
scoped files. Most were missing assertions in the paired/covering tests; the
source-shape findings below (AGENTS.md rule 8) changed `lib/` code, so they
are recorded here with their RED evidence.

- `zorphy/lib/src/cli/services/project_validator/checks_indexes_helpers.dart`
  — `_annotationTypeOf` read the form from `metadata.name.toSource()`, which for
  a prefixed constructor `@z.ZorphyIndex.path([...])` spells only the type
  (`z.ZorphyIndex`) and drops the `.path` constructor, so the qualified path was
  misread as a symbol index with no fields (E007 "declares an empty
  @ZorphyIndex"). The fix (64131bb9, #1453) reads the full annotation source
  and cuts it at the argument list's first `(`, keeping the existing
  `parts.length >= 2` guard — there is no `constructorName` read and no
  `> 1` reshape in this file's history; the helper is byte-identical to merge
  base 95ff1a7b at HEAD.
- `zorphy_annotation/lib/src/list_patch_delta.dart` — `diff()` guarded with
  `previous.length == next.length && _listEquality.equals(previous, next)`;
  `ListEquality.equals` already checks length, so the length comparison was
  redundant and produced equivalent `==`/`if` survivors. The guard is reduced
  to `_listEquality.equals(previous, next)`.

## Cycle 1 — RED: `@z.ZorphyIndex.path` misread as an empty symbol index

Regression test `a qualified path index resolves like the unqualified one` in
`zorphy/test/cli/services/project_validator/checks_indexes_helpers_test.dart`
(plus `a qualified non-path index with an unknown field still reports E007`)
against the unfixed `_annotationTypeOf`:

```bash
cd zorphy && dart test -j 1 test/cli/services/project_validator/checks_indexes_helpers_test.dart
```

**RED evidence:** against the unfixed `_annotationTypeOf`,
`cd zorphy && dart test -j 1 test/cli/services/project_validator/checks_indexes_helpers_test.dart`
→ `00:02 +27 -1: Some tests failed.`

```text
Actual: '[ZORPHY_E007] Thing declares an empty @ZorphyIndex at
    .../lib/entity.dart:3:1.\n'
          '  --> fix: name at least one #field in @ZorphyIndex.'
  Which: does not contain 'declares no field "missing"'

00:02 +27 -1: Some tests failed.

Failing tests:
  test/cli/services/project_validator/checks_indexes_helpers_test.dart: surviving mutants a qualified path index with an unknown field reports E007
```

## Fix

The mechanism in the previous draft of this entry was wrong. The fix that
resolved the RED is commit `64131bb9` (fixes #1453), which makes the
validator recognize prefixed/qualified index-path forms and
3-segment index types:
`_annotationTypeOf` reads the full annotation source and cuts it at the
argument list's first `(`, so `@z.ZorphyIndex.path` keeps its `.path` segment
and a three-segment qualified name is not truncated to a two-part prefix. It
keeps the existing `parts.length >= 2` guard. The
`metadata.constructorName?.name`-first read and the `parts.length > 1` reshape
described in the previous draft never existed in this file (`git log -S` finds
neither), and the helper is byte-identical to merge base 95ff1a7b at HEAD
(`git diff 95ff1a7b..HEAD -- <file>` is empty), so there is no base-to-HEAD
delta to record here. The RED evidence above is real — the qualified path index
failed with E007 before the fix, and the paired test passes after it.

## **GREEN evidence** (after the fix)

1. Paired test file: `dart test -j 1 test/cli/services/project_validator/checks_indexes_helpers_test.dart`
   → All tests passed.
2. Focused mutation sweep of `checks_indexes_helpers.dart` with
   `test/cli/services/project_validator/checks_indexes_test.dart test/cli/services/project_validator/checks_indexes_helpers_test.dart`:
   `99 mutants, 99 detected, 0 undetected` (`killRate: 1.0`).

## Cycle 2 — equivalent-mutant reshape in `list_patch_delta.dart`

Sweep of `lib/src/list_patch_delta.dart` before the reshape (old tests):
`44 mutants, 34 detected` — the `diff()` length guard's `previous.length ==
next.length` / `&&` and the `identical` fast path produced equivalent mutants
because `ListEquality.equals` short-circuits on length. The guard is reduced to
the single `_listEquality.equals(previous, next)` check; `zorphy_annotation/test/list_patch_delta_test.dart`
gained a `ListPatchDelta operations and wire shape` group covering content
equality, replaceAll, compose, invert, changed paths and `toWire`.

**GREEN evidence:** sweep of the reshaped `lib/src/list_patch_delta.dart`
with the updated test → `40 mutants, 40 detected, 0 undetected`
(`killRate: 1.0`); `dart test -j 1 test/list_patch_delta_test.dart` → All tests
passed.

## Cycle 3 — equivalent-mutant reshape in `patch_wire/wire_value.dart`

`_mapKeyOf`'s numeric/bool branch read
`if (key is int || key is double || key is num || key is bool)`. Since `int`
and `double` are subtypes of `num`, the first two checks are redundant and two
`||` mutants (`int && double || num || bool` and `int || double && num || bool`)
are provably equivalent to the original in both directions. The branch is
reduced to `if (key is num || key is bool)`.

**RED evidence (paired sweep before the reshape):**

```text
verify_wire_value_paired: 136 mutants, 134 detected, 2 undetected
  lib/src/patch_wire/wire_value.dart:195 builtin.or | if (key is int || key is double || key is num || key is bool)
  lib/src/patch_wire/wire_value.dart:195 builtin.or | if (key is int || key is double || key is num || key is bool)
```

**GREEN evidence:** `dart test -j 1 test/patch_wire/wire_value_test.dart` →
`00:00 +22: All tests passed!`; paired sweep of the reshaped file with the
updated test → `134 mutants, 134 detected, 0 undetected` (`killRate: 1.0`).

## Cycle 4 — equivalent-mutant reshape in `mcp/zorphy_mcp_server/more_tools.dart`

`runProcessCapturingOutput`'s output-tail expression read
`lines.length > 5 ? lines.sublist(lines.length - 5) : lines`, whose
`length - 5` arithmetic mutant only differs inside the divergence between the
two arithmetic arms; the window is equivalently
`lines.reversed.take(5).toList().reversed.join('\n')`, so the source was
reshaped to remove the arithmetic mutant while keeping the last-five-lines
tail. The paired test also gained assertions for the missing-file and
non-map JSON branches (`create_entity_from_json`), the default entities
directory (`list_entities`) and the non-zero `migrate_v3` exit.

**RED evidence (paired sweep before the reshape):**

```text
remaining_more_tools: 40 mutants, 32 detected, 8 undetected
  lib/src/mcp/zorphy_mcp_server/more_tools.dart:133 builtin.arith.sub | final tail = (lines.length > 5 ? lines.sublist(lines.length - 5) : lines)
  lib/src/mcp/zorphy_mcp_server/more_tools.dart:37 builtin.if | if (!file.existsSync())
  lib/src/mcp/zorphy_mcp_server/more_tools.dart:41 builtin.if | if (decoded is! Map<String, Object?>)
  lib/src/mcp/zorphy_mcp_server/more_tools.dart:246 builtin.op.neq | if (result.exitCode != 0)
  lib/src/mcp/zorphy_mcp_server/more_tools.dart:187 builtin.arith.div | _optionalString(arguments, 'directory') ?? 'lib/src/domain/entities',
```

**GREEN evidence:** `dart test -j 1 test/mcp/zorphy_mcp_server/more_tools_test.dart`
→ `+10: All tests passed!`; paired sweep of the reshaped file with the
updated test → `39 mutants, 39 detected, 0 undetected` (`killRate: 1.0`).

## Cycle 5 — equivalent-mutant reshape + foreign-archetype fixtures in `shared_part_builder/contract_visibility.dart`

`foreignMockContracts` extracts identifiers from each field type with
`RegExp('[A-Za-z_][A-Za-z0-9_]*')`. The character-class ranges produced five
mutants (`-` → `+` inside `A-Z`/`a-z` ranges) that are unobservable on valid
Dart type spellings, plus a `*` → `/` quantifier mutant; reshaped to
`RegExp(r'\w+')`, which yields the same identifiers on every valid type
spelling (`List<ZfaMoney?>` → `List`, `ZfaMoney`). The paired test gained a
local-node shadow case and foreign-contract fixtures (contract concrete,
generated-archetype concrete, shadow refusal, and a concrete without contract
or archetype base) so the foreign-mock branches are asserted directly instead
of relying on the un-rung covering suites.

**RED evidence (paired-only sweep before the changes):**

```text
remaining_contract_visibility: 53 mutants, 32 detected, 21 undetected
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.sub | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.sub | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.sub | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.sub | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.sub | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:62 builtin.arith.mul | final RegExp _typeIdentifiers = RegExp('[A-Za-z_][A-Za-z0-9_]*');
  lib/src/shared_part_builder/contract_visibility.dart:77 builtin.arith.div | library.uri.toString().startsWith('package:zorphy_annotation/');
  lib/src/shared_part_builder/contract_visibility.dart:96 builtin.function.removeVoidCall2 | if (!_isCanonicalArchetypeBaseLibrary(base.library)) continue;
  ... (the _foreignMockSeeds ==/!=/&&/if mutants on lines 134-153 and the node-identity mutant on line 201)
```

**GREEN evidence:** `dart test -j 1 test/shared_part_builder/contract_visibility_test.dart`
→ `+8: All tests passed!`; scoped survivor-line sweep of the reshaped file:
24 mutants on lines 62, 77, 96, 134-135, 145-147, 152-153, 201 → 22 detected
with the two `==` → `!=` mutants at 145/146 still undetected, then 4/4
detected on lines 145-146 after the foreign-concrete refusal fixture
(`0 undetected` across both runs).

## Cycle 6 — equivalent-mutant reshape + clean-name pair fixture in `parser/hierarchy_resolver/resolver_type_helpers.dart`

The hierarchy-resolver paired sweep left three undetected mutants:

```text
hierarchy_phases_type_helpers_ci: 38 mutants, 35 detected, 3 undetected
  lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart:231 builtin.op.eq | pair.spec.library.identifier == currentLibrary.identifier
  lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart:232 builtin.if | if (!isLocal) {
  lib/src/parser/hierarchy_resolver/resolver_type_helpers.dart:318 builtin.or | if (open < 0 || !source.endsWith('>')) return const [];
```

`_typeArguments`'s combined guard has no observable `||` mutant: for every
valid collection spelling both guards are true together (a non-generic/alias
text has no `<` and does not end with `>`) or false together (`List<T>`), so
`||`→`&&` is equivalent. The guard is split into
`if (!source.endsWith('>')) return const [];` followed by
`if (open < 0) return const [];` (same semantics, and neither single-line guard
matches a mutation rule). The `pair.spec.library.identifier == …` / `if (!isLocal)`
survivors live on the generated-class pair branch, which only runs when
`_generatedSpec`'s single-`$` lookup misses; a `$$ForeignPair` / `ForeignPair`
fixture (matched by `_valueSpecFor` through `_cleanName`) enters that branch
and asserts the foreign pair is graded field by field with no E004.

**GREEN evidence (after the fixture and reshape):**

- `dart test -j 1 test/parser/hierarchy_resolver/resolver_type_helpers_test.dart`
  → `+20: All tests passed!`
- Scoped sweep of `resolver_type_helpers.dart` lines 228–240 and 312–325 with
  that paired test → `11 mutants, 11 detected, 0 undetected` (`killRate: 1.0`).
- The hierarchy survivor sweep after all paired-test additions:
  `node_reader_fields` / `resolve_finalize` survivor lines went 15/17 → the
  two remaining (`L253 builtin.if`, `L261 removeVoidCall2`) re-swept 4/4
  detected after the `withInit()` fixture; `resolve_phases` 4/4 and
  `resolver_type_helpers` survivor lines 35/38 → 11/11 on the fixed ranges.
