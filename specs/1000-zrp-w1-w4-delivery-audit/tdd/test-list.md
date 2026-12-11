# TDD test list — 1000: ZRP W1–W4 delivery audit

The issue is an audit: most of its rows verify behavior that already shipped,
so the RED evidence for those rows is the wave's own `tdd/cycle-log.md`
(#843–#846), not a new cycle here. This list covers the two behaviors the
acceptance names that did not exist yet, plus the verification pass.

| # | Behavior | Test file | State |
|---:|---|---|---|
| 1 | The mock seeder never emits a null composite key component: the seeded instance's `encodeKey` map has every component non-null, `validateKey` answers ok, `single(seed:)` is deterministic and distinct seeds yield distinct digests | `zorphy/test/emission/composite_key_mock_seed_test.dart` | green (characterization: the seeder already held by construction, now asserted) |
| 2 | Every scalar kind of the `Listing` matrix offers its full filter and sort surface: `String` / `int` / `double` / `bool` / enum / temporal-millis int / `String?` / `int?` | `zorphy_annotation/test/zorphy_field_test.dart` (`issue #1000 — field-kind × filter × sort contract`) | green (characterization: #845 delivered the members, this pins the cross-product) |

## Verification pass

The audit table (in `spec.md`) records, per wave, the command that proved each
acceptance row or the issue that owns it. All named test files, the wire
capability matrix and the api golden pass on this tree. The mutation gate is
deferred to the merge task: a local sweep of the manifest costs over an hour
on this host (see `specs/845-query-field-family/tdd/test-list.md`), and the
merge gate is the fleet's whole-suite owner.

## Not in this PR

- #996 `@ZorphyIndex`, #997 typed composite key, #999 docs/skill sections and
  the CHANGELOG repair, `zuraffa_core#236` kernel `watchQuery` index lookup.
