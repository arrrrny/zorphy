# TDD Cycle Log — Issue #1560 (compact+time and signed-year ISO calendar in `_hasValidIsoCalendar`)

Append-only evidence for `zorphy_annotation/lib/src/patch_wire/wire_value.dart`
(`_hasValidIsoCalendar`, lines 341-379) carried by `fix/issue-1560`.
Companion test: `zorphy_annotation/test/patch_wire/wire_value_test.dart`,
group `G13 compact+time and signed-year ISO calendar validation (#1560)`.

## Defect

`_hasValidIsoCalendar` returned `true` for any string its matchers did not
fully recognize (line 367, `if (match == null) return true;`), and the
extended matcher was not anchored and carried no timezone/fraction handling.
So `DateTime.tryParse`'s silent normalization of out-of-range components
leaked through for compact+time (`20200142T120000Z` -> `2020-02-11`) and
signed-year (`+002020-01-42` -> `2020-02-11`) dates, and offset-suffixed
times (`2020-01-01T00:00:00+24:00` -> `2019-12-31`) were accepted with a
shifted instant instead of a `FieldViolation`. #215 / #1445 guards covered
dash-extended and bare compact forms but not these shapes.

## Cycle 1 — RED: the new G13 tests fail against the unfixed matcher

**Test-first step.** The `G13` group was added to
`zorphy_annotation/test/patch_wire/wire_value_test.dart` before any `lib/`
edit: it drives both public surfaces that share the guard —
`ZorphyPatchWire.asDateTime` and `ZorphyPatchWire.mapKey<DateTime>` — over the
issue's acceptance cases plus the offset/hour/minute bounds the prescribed
implementation calls for.

**RED evidence (command run, output excerpted):**

- `cd zorphy_annotation && dart test test/patch_wire/wire_value_test.dart -j 2 -n "G13"`
  against the pre-fix tree → `00:00 +0 -4: Some tests failed.`; excerpt:
  - `an out-of-range day in compact+time is a violation, not normalized`
    — `Expected: null` / `Actual: DateTime:<2020-02-11 12:00:00.000Z>`
    / `must reject 20200142T120000Z`
  - `an out-of-range timezone offset is a violation, not normalized`
    — `Expected: null` / `Actual: DateTime:<2019-12-31 00:00:00.000Z>`
    / `must reject 2020-01-01T00:00:00+24:00`
  - `valid compact+time and signed-year dates still parse (both paths)`
    — `must reject key 20200142T120000Z` (the map-key path accepted it)
  - `out-of-range extended components and offsets stay rejected`
    — `must reject 2020-01-31T12:00:00+24:00`
      (`Actual: DateTime:<2020-01-30 12:00:00.000Z>`)

**GREEN step.** The matcher now owns one anchored grammar for every
ISO-8601 spelling `DateTime.tryParse` accepts (signed/unsigned 4-6 digit
years, extended and compact, optional time with fraction, `Z`/`±HH`/`±HHMM`/
`±HH:MM` offsets, `[T ]` separator), validates every component
(month/day incl. leap years, hour 0-23, minute/second 0-59, offset hour
0-23 / minute 0-59), and fails closed on anything it does not fully match.
A standalone replica was diffed against `DateTime.tryParse` acceptance over a
111-string battery before landing: 0 regressions, 0 wrong accepts, 0
wideners.

**GREEN evidence.** (filled after the fix lands — see the fix commit)