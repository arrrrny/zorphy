# TDD Cycle Log — 463: cross_entity_import_detector.dart mutation coverage

Scope: `zorphy/lib/src/analysis/cross_entity_import_detector.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/cross-entity-imports-baseline \
  .dart_tool/cross-entity-imports-mutation.xml
```

```text
Found 148 mutations in 1 source files!
OK: 22/148 (14.86%) mutations were not detected!
Total tests: 148
Undetected Mutations: 22 (14.86%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: B
```

The first aggregate-command attempt timed out after ten minutes before writing a
report. The retry used the same format-aware command with the focused runtime test
file explicitly named.

**RED evidence (focused suite before fixture correction):**

> Internal note — this RED run predates the fixture correction and is **not**
> reproducible from the checked-in tree (which carries 30 green tests). The
> correction landed in commit `ecd4421` ("test(mutation): cover cross-entity
> import detection"); the `+18 -6` below is the pre-correction focused run,
> kept as a historical note rather than as reproducible TDD proof.

```bash
dart test -j 2 test/runtime/cross_entity_import_detector_evaluated_test.dart
```

```text
→ 00:00 +18 -6: Some tests failed.
Failing tests:
  detect detects nullable final generic map and duplicate references
  detect requires the exact canonical path suffix for an import
  detect returns an empty result for Zorphy sources without references
  detect scans canonical imports from source when URIs are not supplied
  ... and 2 more.
```

Survivors covered four groups:

- regex/guard mutants that were equivalent because `_fieldTypeRegex` already
  guarantees a non-empty `$Type` match;
- block-comment boundary and closing-delimiter arithmetic;
- import-keyword boundary and end-of-input arithmetic;
- `_isWordChar` range boundaries whose result was unobservable after the quoted
  URI check.

## Cycle 2 — GREEN and mutation verification

The field regex now matches `$Type` directly, removing the redundant `final`
prefix and clean-name guard. The import scanner keeps its source-boundary check
but removes the redundant `_isWordChar` prefilter; longer identifiers still fail
the boundary or immediate-quote checks. Focused tests add digit-bearing type
names, non-slash star input, terminal slash input, exact block-comment delimiter
recovery, and terminal `import` input.

The focused suite passes **30/30 tests**. The final format-aware sweep kills
**101/101 mutants**, with zero undetected, timeout, and not-covered results.

```bash
dart run mutation_test -f xunit -o .dart_tool/cross-entity-imports-final-2 \
  .dart_tool/cross-entity-imports-mutation.xml
```

```text
Found 101 mutations in 1 source files!
OK: 0/101 (0.00%) mutations were not detected!
Total tests: 101
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **588 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.
