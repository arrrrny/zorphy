# TDD Cycle Log — 1446: ZorphyIntentDigest UTF-16 vs UTF-8 key sort + JS/VM double divergence

Scope: `zorphy_annotation/lib/src/intent.dart` (UTF-8 key-order sort, `maxDepth`
exposure), `zorphy_annotation/test/intent_test.dart` (the paired test),
`zorphy_annotation/api.txt` (public-API golden for the new optional parameter).

Bug mode (issue #1446): reproduce → red → fix → green, slice first, full suite
once before the final push.

## Cycle 1 — RED→GREEN: map keys must sort by UTF-8 bytes, not UTF-16 (#1446 acceptance 1)

The doc at `intent.dart:11` promises "byte-wise on their UTF-8 form" but the
code did `keys.sort()` (UTF-16 `String.compareTo`). For keys mixing
supplementary-plane `U+1F600` with BMP `U+E000` the orders invert: UTF-16 puts
the surrogate pair first (0xD83D < 0xE000), UTF-8 puts U+E000 first
(0xEE 0x80 0x80 < 0xF0 0x9F 0x98 0x80).

**RED evidence (pre-fix, VM):**
`dart test -j 2 test/intent_test.dart` →
```
00:00 +8 -1: ... UTF-8 key order (#1446) sorts map keys by UTF-8 bytes, not UTF-16 code units [E]
  Expected: a value less than <12>
    Actual: <19>
```
(U+E000 at index 19, U+1F600 at index 12 — inverted order on VM too.)

**RED evidence (pre-fix, JS target):** `dart compile js` + `node` on a scratch
repro printed `keyOrder={"fields":{"😀":1,"<U+E000>":2},...}` — supplementary
first, the UTF-16 bug, on the JS target as well.

**Fix:** `_sortKeysByUtf8` comparator over `utf8.encode` byte sequences, used
in place of `keys.sort()` in `_canonicalJson`.

**GREEN evidence (post-fix):** same VM test passes (all 12 in
`intent_test.dart` green); the 5-file slice (all test files naming
`ZorphyIntentDigest`) green at 41 tests; JS repro now prints
`keyOrder={"fields":{"<U+E000>":2,"😀":1},...}` — U+E000 first, correct UTF-8
order on the JS target.

## Cycle 2 — RED→GREEN: expose optional `maxDepth` on compute/canonicalJson (#3 acceptance 3)

The private `_canonicalJson` hardcoded `maxDepth = zorphyWireMaxDepth`; the
public `compute`/`canonicalJson` exposed no `maxDepth` parameter.

**RED evidence (pre-fix):** with the fix stashed, pre-fix
`compute`/`canonicalJson` (HEAD lines 36/44) had no `maxDepth` parameter, so
the new tests fail to compile:
```
test/intent_test.dart:177:56: Error: No named parameter with the name 'maxDepth'.
test/intent_test.dart:182:50: Error: No named parameter with the name 'maxDepth'.
test/intent_test.dart:190:62: Error: No named parameter with the name 'maxDepth'.
test/intent_test.dart:197:11: Error: No named parameter with the name 'maxDepth'.
```
(compile red — the reported absence of the parameter.)

**Fix:** optional named `int maxDepth = zorphyWireMaxDepth` on both
`compute` and `canonicalJson`, passed through to `_canonicalJson`.

**GREEN evidence (post-fix):** both maxDepth tests pass; 5-file slice green
(41 tests); `dart analyze` on the touched paths clean;
`dart run api_summary --check` green after regenerating `api.txt` for the new
public signature.

## Cycle 3 — #2 (whole-number doubles) NOT FIXED IN CODE: verified platform/contract blocker

The issue asks to normalize whole-number doubles consistently across VM and JS
("canonical integer representation or documented rule tested on both"). This
could not be implemented without breaking the repo's deliberate, guarded
contract, so it is reported, not shipped:

- On dart2js, int `2` and double `2.0` are the SAME runtime value:
  `identical(2, 2.0) == true`, both `is int` and `is double` true, even for a
  computed `4.0/2.0`. The canonicalizer therefore cannot render a JS whole
  double as `2.0` distinct from its int — any double-specific rendering would
  also rewrite the int on JS, diverging from VM ints.
- The repo guards int/double distinctness deliberately:
  `zorphy_annotation/test/intent_test.dart` (`int zero and double zero stay
  distinct`) and `zorphy/test/generation/polymorphic_intent_digest_test.dart:671`
  (`an int and a double never canonicalize to the same bytes`). Collapsing
  whole doubles to the integer form to force cross-target parity would fail
  both — a gate weakening the brief forbids.
- A `double.toString()` fold was prototyped and proven inert for the reported
  case (the JS whole double is int-routed before `_canonicalDouble`), so it
  was not shipped.

**Decision:** leave #2 unticked. Resolving it needs a maintainer decision to
either (a) explicitly collapse the guarded #1197 int/double distinction (with
the two tests updated), or (b) a generator change that preserves the double
type past the `Map<String, Object?>` boundary. Both are out of scope for this
fix and change a deliberate contract. The VM canonical double form is already
correct (`2.0`); the JS residual is the dart2js runtime collapse, verified
above.

## Cycle 4 — tests added (#4 acceptance 4)

Added to `zorphy_annotation/test/intent_test.dart` (the 1:1 paired test):
- non-BMP key-ordering test (UTF-8 vs UTF-16) — the Cycle 1 RED→GREEN test,
  plus a BMP-alphabetical no-regression test;
- whole-number double contract test (`2.0`/`100.0` keep the `.0` form and stay
  distinct from int; non-whole unchanged) — pins the VM contract and the
  distinctness guard;
- `maxDepth` passthrough tests for `compute` and `canonicalJson` — the Cycle 2
  RED→GREEN tests.

All pass in the post-fix slice and the full suite.

## Cycle 5 — #1502 whole-number double cross-target rule: documented and tested on both (no source behavior change)

The follow-up issue #1502 asks to normalize whole-number doubles across VM and
JS ("canonical integer representation or documented rule tested on both"). The
code-level fixes are blocked on a platform/contract decision (Cycle 3), so this
cycle delivers the item's OWN documented-rule alternative: the rule is now
documented and pinned by a check running on BOTH targets, with no lib/ source
behavior change and no guarded-contract weakening.

**Before (the gap):** VM behavior was correct and suite-tested (Cycle 4), but
the JS collapse existed only in a scratch repro (Cycle 3) — no permanent test
exercised the JS target and the rule was undocumented. Measured: on dart2js
`identical(2, 2.0) == true` and int 2 / double 2.0 both produce
`{"fields":{"v":2},"intentName":"N"}`; on VM they differ
(`..."v":2.0` vs `..."v":2`).

**Change (characterization/pinning — no lib/ source change, so no RED: no
behavior is added or altered; the gap closed was the absence of a permanent
cross-target test and the documentation):**
- `zorphy_annotation/tool/whole_double_cross_platform_check.dart` (new): plain
  main asserting the platform rule; run on VM (`dart run …`) and JS
  (`dart compile js … && node …`). Exit 0 = rule holds on that runtime.
- `zorphy_annotation/test/intent_test.dart`: one platform-aware test in the
  #1446 whole-number-double group — asserts the VM contract on VM and the
  documented dart2js collapse when run on a runtime where `identical(2, 2.0)`.

**GREEN evidence (real commands/outputs):**
- VM suite: `dart test -j 2 test/intent_test.dart` → `00:00 +15: All tests
  passed!` (15 tests, including the new `whole-number double rule across VM and
  dart2js (#1502)`).
- Tool on VM: `dart run tool/whole_double_cross_platform_check.dart` →
  `runtime: VM (int and double distinguishable)` … `PASS`.
- Tool on JS: `dart compile js tool/whole_double_cross_platform_check.dart -o
  /tmp/x.js && node /tmp/x.js` → `runtime: dart2js (int and a whole double are
  one runtime value)`, `double 2.0 -> {"fields":{"v":2},"intentName":"N"}`,
  `PASS` (the `.0` cannot survive the runtime collapse — the documented rule).
- `dart format --output=none --set-exit-if-changed` on the touched paths → exit
  0 (clean).
- `dart analyze` on the touched paths → `No issues found!` exit 0. Package-wide
  `dart analyze --fatal-warnings` reports 6 PRE-EXISTING issues in untouched
  files (`test/set_patch_op_test.dart` infos, `test/set_patch_delta_test.dart`
  warning) — the identical count with this change stashed, so this change adds
  zero; disclosed, not fixed (out of scope).

**Not done (and why, per the issue body):** the byte-parity code paths —
(a) collapse the guarded #1197 distinction (would fail the two guard tests; needs
the maintainer's decision + test updates) and (b) a generator change preserving
the double type past `Map<String, Object?>` — are deliberately not attempted:
both change a deliberate contract or need that decision, and the brief forbids
weakening a gate to manufacture a green. The item is satisfied via its own
"documented rule tested on both" alternative. Full-suite run is the merge gate's
job (forklift#1184 / repo test-run slicing rule), not this implement task.
