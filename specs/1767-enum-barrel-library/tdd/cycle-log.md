# Cycle Log — 1767: enum/barrel emitter emits a named library declaration

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2027-01-02. Pool task 9858a8e1-83a2-4515-a77a-7dc6bbfad5c6
(Implement Issue 1767 — arrrrny/zorphy). Branch `fix/issue-1767`.

---

## The defect

The enum barrel emitter (`_updateEnumIndexFile` in
`zorphy/lib/src/cli/entity_creator/enum_helpers.dart`) passed
`name: 'enums'` into `EntityTemplateGenerator.emitLibrary`, which set a
code_builder `Library` name and emitted `library enums;` at the top of
`enums/index.dart`. A current analyzer (Dart 3.13+) flags that as
`unnecessary_library_name` in a re-export barrel.

## **RED evidence** (before the fix)

- New regression test, committed first:
  `test/cli/entity_creator_emission_test.dart` →
  `enum barrel emits no named library declaration (unnecessary_library_name)`
  asserts the barrel has no `library` declaration.

  ```
  dart test -j 2 test/cli/entity_creator_emission_test.dart \
    --name "enum barrel emits no named library declaration"
  ```
  → `+0 -1` — `Expected: not contains 'library enums;'` /
  `Actual: 'library enums; // Auto-generated enum barrel file\n\n// Exports
  all enums for easy importing\nexport \'zebra.dart\';\n'`

- Before/after analyzer evidence (scratch package analyzing the generated
  barrel with `unnecessary_library_name` enabled):

  ```
  # BEFORE (unfixed emitter)
  info - lib/src/domain/entities/enums/index.dart:1:9 - Library names are not
  necessary. Remove the library name. - unnecessary_library_name
  1 issue found.
  ```

## GREEN (after the fix)

`_updateEnumIndexFile` now calls `EntityTemplateGenerator.emitLibrary(specs)`
without the `name:` argument, so the barrel carries only the header comment and
exports. The stale assertion that encoded the buggy output
(`expect(source, contains('library enums;'))`) was updated to assert the
absence; the new regression test covers it.

```
# AFTER (fixed emitter) — barrel content
// Auto-generated enum barrel file
// Exports all enums for easy importing
export 'alpha.dart';
export 'zebra.dart';

dart analyze   # scratch package, lint enabled
→ No issues found.
```

- `dart test -j 2 test/cli/entity_creator_emission_test.dart \
    test/cli/generators/entity_template_generator_test.dart` → `All tests
  passed!` (103 tests, incl. the new regression test and the updated stale
  assertion).
- `dart analyze --fatal-warnings` (package-wide) → `No issues found!`
- `dart format --output=none --set-exit-if-changed` on the two touched files →
  clean (exit 0).

## Slices run

`test/cli/entity_creator_emission_test.dart` + `test/cli/generators/
entity_template_generator_test.dart` (the emitter's area), package-wide
`dart analyze --fatal-warnings`, format check on touched paths. Full suite
deferred to the merge gate (`scripts/local_ci.sh`).