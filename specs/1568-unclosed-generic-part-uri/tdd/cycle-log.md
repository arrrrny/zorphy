# Cycle Log — 1568: an unclosed generic is not canonical; part URIs/paths normalize

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-30. Issue: arrrrny/zorphy#1568.

---

## Cycle 1 — RED: the unclosed generic and the `./`/Windows part paths are mishandled

**Test-first step.** Wrote the regression cases BEFORE any production change,
in the mirrored pairs:
- `zorphy/test/canonical_json_test.dart` (pair for `lib/src/canonical_json.dart`)
  plus the shared body `zorphy/test/support/canonical_json_test_suite.dart`
  (also the mutation sweep's home),
- `zorphy/test/validator_test.dart` (pair for `lib/validator.dart`).

**RED evidence (command run, output excerpted):**

- `cd zorphy && dart test -j 2 test/canonical_json_test.dart`
  → `00:00 +11 -2: Some tests failed.`
  - `an unclosed generic has no canonical JSON form (#1568)` — `Expected: false` / `Actual: <true>` (`hasCanonicalJsonForm('List<int')` was accepted as canonical).
  - `unclosed generics are not canonical (#1568) an unclosed List/Map is rejected, never accepted` — `Expected: false` / `Actual: <true>` at `test/support/canonical_json_test_suite.dart:138`.

- `cd zorphy && dart test -j 2 test/validator_test.dart`
  → `00:00 +43 -3: Some tests failed.`
  - `validateSource a part directive with a leading ./ prefix is accepted (#1568)` — `Expected: empty`
  - `validateSource a Windows filePath resolves its basename (#1568)` — `Expected: empty`
  - `validateSource a part URI with a Windows separator is accepted (#1568)` — `Expected: empty`
  (each reported `ZORPHY_L0_MISSING_PART_DIRECTIVE` for a file that should be clean; the other 43 tests stayed green).

**Fix (commit 75c39a57).** `_hasCanonicalJsonForm` returns false when a type
argument opens without a closing `>` (dropping the dead tolerant substring
arm); `_basename` unifies separators; `_validatePartDirective` compares part
URIs after unifying separators and dropping a leading `./` (null URI fails
closed). `test-pairing-baseline.txt` drops the now-asserted
`zorphy/lib/src/canonical_json.dart` grandfathered entry.

**GREEN (same commands after the fix):**
- `dart test -j 2 test/canonical_json_test.dart` → `00:00 +13: All tests passed!`
- `dart test -j 2 test/validator_test.dart` → `00:00 +46: All tests passed!`
- callers green: `test/validator/archetype_validator_test.dart` (+25),
  `test/shared_part_builder/builder_core_build_test.dart` (+3).

**Sliced, not the full suite** (the merge gate owns full suites, forklift#1184):
ran the two pairs and their caller tests; `dart format --set-exit-if-changed`
clean on touched paths; `dart analyze --fatal-warnings` reports no new issue
in the touched files — the 73 errors it lists in `test/audit/` and `example/`
are pre-existing on pristine HEAD (generated-code-dependent areas), none in
the touched files.
