---
feature: 1560-iso-calendar-guard
branch: fix/issue-1560
loop: outside-in
profile: .specify/memory/tdd-profile.md
spec_criteria: 4
planned_at: df650795
updated_at: df650795
suite_baseline: green
---
# Test List — 1560: compact+time and signed-year ISO calendar in `_hasValidIsoCalendar`

Backfilled from `tdd/cycle-log.md` (issue #1560). The defect: `_hasValidIsoCalendar`
returned `true` for any string its matchers did not fully recognize and the
extended matcher was not anchored and carried no timezone/fraction handling,
so `DateTime.tryParse`'s silent normalization of out-of-range components
leaked through for compact+time (`20200142T120000Z`), signed-year
(`+002020-01-42`) and offset-suffixed times. Fix: one anchored grammar for
every ISO-8601 spelling `DateTime.tryParse` accepts, validating every
component, failing closed on anything it does not fully match.

| # | Behavior | State | Test file |
| --- | --- | --- | --- |
| 1 | An out-of-range day in compact+time is a violation, not normalized (`20200142T120000Z` rejected) | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| 2 | An out-of-range timezone offset is a violation, not normalized (`+24:00` rejected) | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| 3 | Valid compact+time and signed-year dates still parse, on both the `asDateTime` and `mapKey<DateTime>` paths | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |
| 4 | Out-of-range extended components and offsets stay rejected (`2020-01-31T12:00:00+24:00`) | DONE | `zorphy_annotation/test/patch_wire/wire_value_test.dart` |

## Evidence

- `cd zorphy_annotation && dart test test/patch_wire/wire_value_test.dart -j 2 -n "G13"` → 4 red on the pre-fix matcher, green on the fix; full file `+30: All tests passed!` (the four G13 tests green; pre-existing #215/#1445 cases untouched).
- A standalone replica was diffed against `DateTime.tryParse` acceptance over a 111-string battery before landing: 0 regressions, 0 wrong accepts, 0 wideners.
- `dart analyze --fatal-warnings` clean.