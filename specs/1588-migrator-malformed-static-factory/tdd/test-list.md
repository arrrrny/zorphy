# TDD Test List — 1588: malformed migrator static factories skip cleanly

Feature: `ZorphyRenderer._parseStaticFactory` treats a malformed (truncated)
or empty static factory as a skip-with-diagnostic instead of crashing — the
renderer emits a structured warning naming the class and the snippet, omits
the factory from the migrated source, and still renders every valid static
factory, with no `StateError: No element`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A truncated static factory parses to a holder with no method declaration: it is skipped and absent from the output, while a valid static factory in the same class still renders | `zorphy_migrator/test/mapping_test.dart` | COMPLETE |
| 2 | Each skipped factory (malformed and empty) records a structured diagnostic naming the class and the snippet, and the valid factory still renders | `zorphy_migrator/test/mapping_test.dart` | COMPLETE |

## RED → GREEN evidence

See `tdd/cycle-log.md` in this directory: the RED regression test landed
before the guard (`a059d074`), and the green runs plus the API-golden check
are recorded there.
