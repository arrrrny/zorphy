---
feature: 1576-import-resolver-symlink-tokens
branch: fix/issue-1663
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 2
planned_at: fe37ae6b
updated_at: fe37ae6b
suite_baseline: green
---
# Test List — 1576: symlink-safe umbrella scan & exact Uint8List match in ImportResolver

Backfilled by issue #1663: PR #1627 added `tdd/cycle-log.md` and the
implementation/test files but missed this `tdd/test-list.md`. Every behavior
below is credited `DONE` where the existing
`zorphy/test/cli/services/import_resolver_test.dart` (`issue #1576` group) asserts
it — no new production code in this backfill, the fix already landed in #1627.

## Outer loop: acceptance behaviors

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| A1 | `ImportResolver._dartFiles` does not follow symlinks: a symlinked directory escaping the umbrella lib is not scanned, while real umbrella types are still discovered | #1576 acceptance 1 | example | DONE | `zorphy/test/cli/services/import_resolver_test.dart` → "a symlinked directory escaping the umbrella lib is not scanned" |
| A2 | Custom types like `MyUint8ListWrapper` do not trigger a false `dart:typed_data` import, in both `resolveImports` and `resolveSubtypeImports` (exact type-token match, not substring) | #1576 acceptance 2 | example | DONE | `zorphy/test/cli/services/import_resolver_test.dart` → "a custom MyUint8ListWrapper field does not import dart:typed_data" and "resolveSubtypeImports has the same false-positive fix" |

## Unit behaviors (controls — the fix must not over-reach)

| id | behavior | traces | kind | state | test |
|----|----------|--------|------|-------|------|
| U1 | A real `Uint8List` field still imports `dart:typed_data` | #1576 no-over-reach controls | example | DONE | `zorphy/test/cli/services/import_resolver_test.dart` → "a real Uint8List field still imports dart:typed_data (no over-reach)" |
| U2 | A nullable `Uint8List?` field still imports `dart:typed_data` | #1576 no-over-reach controls | example | DONE | `zorphy/test/cli/services/import_resolver_test.dart` → "a nullable Uint8List? field still imports dart:typed_data" |
| U3 | `Uint8List` inside a generic (`List<Uint8List>`) still imports `dart:typed_data` | #1576 no-over-reach controls | example | DONE | `zorphy/test/cli/services/import_resolver_test.dart` → "Uint8List inside a generic still imports dart:typed_data" |

## Out of scope

- Nothing beyond the two #1576 acceptance behaviors and their three
  no-over-reach controls. This backfill adds the test-list artifact only; it
  changes no `lib/` source and adds no new test file (the regression test is the
  pre-existing completeness guard, see Verification commands).

## Verification commands

- Completeness gate (this backfill's regression test — red on base `fe37ae6b`
  with `Actual: ['1576-import-resolver-symlink-tokens']`, green with this file):
  `cd zorphy && dart test -j 2 test/release/tdd_backfill_completeness_test.dart`
- The traced tests (all six, incl. the three controls):
  `cd zorphy && dart test -j 2 test/cli/services/import_resolver_test.dart`