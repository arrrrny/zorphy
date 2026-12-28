# Cycle Log — 1421: ImportResolver emitted a spurious relative import for umbrella-provided $-prefixed field types

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-28. Issue: arrrrny/zorphy#1421 (remediation for failed pool
task 87740b5a-952f-41fc-81a6-d9420c17d55e). Branch `fix/issue-1421`.

---

## The bug (red)

`ImportResolver` treated ANY `$`-prefixed field type as a local zorro sibling
and emitted a relative import, with no check that the sibling directory exists
or that the type is umbrella-provided. For an umbrella-provided `$ZfaMoney`
(from the zuraffa_core barrel, no local `zfa_money/` entity) this emitted the
broken `import '../zfa_money/zfa_money.dart';` into regenerated zorro hosts
(analyzer `uri_does_not_exist` — the zuraffa_commerce #1420 symptom). The
subtype path had the same defect plus a dead `r'\$'` guard (raw string =
backslash + dollar, never matches), so subtype `$` fields without a sibling
were misrouted to the enum import instead.

**Test-first.** Wrote the strict paired test
`zorphy/test/cli/services/import_resolver_test.dart` (umbrella emission +
genuine-sibling-still-relative + no-overreach, for both `resolveImports` and
`resolveSubtypeImports`) BEFORE the fix.

**RED evidence**

- `cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart` → `00:00 +3 -2: Some tests failed.`

  Two failures, both the reported defect (original resolver, new test):
  - `resolveImports` with `$ZfaMoney` (no local sibling) emitted
    `import '../zfa_money/zfa_money.dart';` instead of the umbrella import.
  - `resolveSubtypeImports` with `$ZfaMoney` (no local sibling) emitted
    `import '../enums/index.dart';` — the dead `r'\$'` branch misrouted it
    to the enum fallback.

Full output:

```
$ cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart
00:00 +0 -1: resolveImports — umbrella-provided $-#1421 umbrella-provided $ZfaMoney with no local sibling emits the umbrella, not a relative import [E]
  Expected: not contains 'import \'../zfa_money/zfa_money.dart\';'
    Actual: Set:['import \'../zfa_money/zfa_money.dart\';']
  An umbrella-provided $-type must not get a local-sibling relative import (issue #1421).
00:00 +2 -2: resolveSubtypeImports — umbrella-provided $-#1421 umbrella-provided $ZfaMoney subtype field with no local sibling emits the umbrella, not a relative import [E]
  Expected: contains 'import \'package:zuraffa_core/zuraffa_core.dart\';'
    Actual: Set:['import \'../enums/index.dart\';']
00:00 +3 -2: Some tests failed.
```

The two failures are the reported defect (broken relative import; subtype
misroute to the enum fallback).

## The fix (green)

`zorphy/lib/src/cli/services/import_resolver.dart`: in both `resolveImports`
and `resolveSubtypeImports`, split the non-external `$`-prefixed case on the
local sibling directory — sibling directory present keeps the relative import,
absent emits the zuraffa_core umbrella import
(`package:zuraffa_core/zuraffa_core.dart`) instead. Removed the dead
`r'\$'` guard in `resolveSubtypeImports` so its `$` branch is live and
matches the main path. All other branches (external, non-`$` with sibling,
enum fallback) unchanged.

Also updated two fixtures that had silently pinned the buggy no-directory `$`
behavior to genuine local siblings so they test the real contract:
`zorphy/test/runtime/import_resolver_test.dart` (`$Country` now creates its
sibling directory) and `zorphy/test/cli/services/external_type_field_test.dart`
(`MixedHolder` now writes `sibling_entity/sibling_entity.dart` declaring
`abstract class $SiblingEntity;`).

**GREEN evidence (after the fix):**

```
$ cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart
00:00 +5: All tests passed!

$ cd zorphy && dart test -j 2 test/runtime/import_resolver_test.dart
00:00 +24: All tests passed!

$ cd zorphy && dart test -j 2 test/cli/services/external_type_field_test.dart
00:00 +7: All tests passed!
```

The full suite / merge gate (`./scripts/local_ci.sh`, run detached via
`scripts/gate_detached.sh` + `zci`) is reported in the PR body.

---

## #1422 — forward references must not be umbrella-classified (review of #1422)

The #1421 umbrella fallback umbrella-ed EVERY `$`-prefixed type with no local
sibling directory. That misclassifies a LOCAL forward reference (an entity
created later, `field_normalizer` #308) as umbrella-provided: `Order` with
`customer:Customer?` generated before `Customer` kept the
`package:zuraffa_core/zuraffa_core.dart` import and could not resolve its local
`$Customer` until regenerated. Fix: umbrella only for KNOWN zuraffa_core
archetypes (`_zuraffaCoreEntityTypes`); any other no-directory `$`-type keeps
its relative import.

**Test-first.** Added the forward-reference regression to
`zorphy/test/cli/services/import_resolver_test.dart` (both `resolveImports`
and `resolveSubtypeImports`, `$Customer` with no sibling directory → relative).

**RED evidence (pre-fix code, umbrella-everything):**

```
$ cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart
00:00 +5 -1: local forward references keep the relative import (review #1422) $Customer (a local entity created later) with no sibling directory keeps the relative import, not the umbrella [E]
  Expected: contains 'import '../customer/customer.dart';'
    Actual: Set:['import 'package:zuraffa_core/zuraffa_core.dart';']
      Which: does not contain 'import '../customer/customer.dart';'
00:00 +5 -2: local forward references keep the relative import (review #1422) $Customer subtype forward reference with no sibling keeps the relative import, not the umbrella [E]
  Expected: contains 'import '../customer/customer.dart';'
    Actual: Set:['import 'package:zuraffa_core/zuraffa_core.dart';']
00:00 +5 -2: Some tests failed.
```

→ `00:00 +5 -2: Some tests failed.` (both failures are the reported defect:
the forward reference got the umbrella import instead of the relative one)

**GREEN evidence (after the fix):**

```
$ cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart test/cli/services/external_type_field_test.dart
00:00 +14: All tests passed!
$ cd zorphy && dart test -j 2 test/runtime/import_resolver_test.dart
00:00 +24: All tests passed!
$ dart analyze lib/src/cli/services/import_resolver.dart
No issues found!
```

sliced: cli/services + runtime resolver tests and the `external_type_field`
fixture; full suite deferred to the merge gate.
