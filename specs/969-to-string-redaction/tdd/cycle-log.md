# Issue #969 — redacted `toString()` fields: TDD cycle log

Feature: `@ZorphyRedacted()` on a getter or a real field is read by the
resolver into `ZorphyFieldIr.isRedacted`, forwarded by the composer into
`PolymorphicField.isRedacted`, and the generated `toString()` prints
`<redacted>` instead of the field's value.

Every command was run from the `/tmp` clone of `arrrrny/zorphy` on
`fix/issue-969`, in the package directory named in its transcript.

---

## Cycle 1 — a redacted field never reaches the toString string

`_toString` interpolated every field unconditionally, so a cookie's bearer
secret (the issue's `CookieRecord.value`) was printed verbatim by any log line
or crash report. The regression test composes a library through the real
pipeline (resolver -> IR -> composer -> emitter) with one redacted abstract
getter, one redacted real field and unredacted siblings.

**RED evidence (commands run):**

```
$ cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart
...
  Expected: contains 'password: <redacted>'
    Actual: ... the composed library ...
     Which: does not contain 'password: <redacted>'

00:16 +1 -2: Some tests failed.

Failing tests:
  test/emission/polymorphic_class_emitter_test.dart: zorphy#969 — a @ZorphyRedacted() field is never printed a redacted getter is masked in toString
  test/emission/polymorphic_class_emitter_test.dart: zorphy#969 — a @ZorphyRedacted() field is never printed a redacted real field is masked in toString
dart test -j 2 test/emission/polymorphic_class_emitter_test.dart → 00:16 +1 -2: Some tests failed.
```

The third case (an unannotated field still interpolates) was already green, so
the failure is exactly the mask, not the fixture.

**GREEN:**

```
$ cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart
00:19 +3: All tests passed!
```

The implementation adds `ZorphyRedacted` to
`zorphy_annotation/lib/src/archetypes.dart`, registers
`zorphyRedactedChecker` beside the domain-bool checker, reads it in
`_declaredFields` from the getter and from the declaring field (the two
declaration shapes `@ZorphyDomainBool` already supports), carries it on
`ZorphyFieldIr` and `PolymorphicField` (including `substituteFieldScope`), and
renders `redactedMarker` instead of the interpolation. Nothing else reads the
flag: the wire codec, equality, `copyWith` and the patch envelope are
unchanged.

---

## Remaining coverage (written after the fix, green on the final slice)

Each row of `tdd/test-list.md` is asserted at the layer that owns it, and each
touched source keeps its mirrored pair:

- `zorphy_annotation/test/archetypes_test.dart` → `00:00 +2: All tests passed!`
- `zorphy/test/parser/archetype_parser_test.dart`,
  `zorphy/test/parser/polymorphic_ir_test.dart` and
  `zorphy/test/parser/hierarchy_resolver_test.dart` → green in the final slice
  run recorded below.
- `zorphy/test/emission/archetype_composer_test.dart` → `00:15 +2: All tests passed!`

The slice, not the whole suite (the merge task owns the whole-suite run):

```
$ cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter_test.dart test/emission/archetype_composer_test.dart test/parser/archetype_parser_test.dart test/parser/polymorphic_ir_test.dart test/parser/hierarchy_resolver_test.dart
01:49 +38: test/parser/polymorphic_ir_test.dart: @ZorphyRedacted (zorphy#969) the flag is read from a getter and from a real field, off by default
01:51 +39: All tests passed!
```

`dart analyze` is clean on every touched lib and test file, in both packages.
