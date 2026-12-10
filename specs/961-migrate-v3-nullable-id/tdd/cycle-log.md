# TDD Cycle Log — Issue #961 (migrate_v3 must not assign a principal key to a nullable id)

Append-only evidence for the `zorphy/lib/src/migration/v3_codemod.dart` change
carried by `fix/issue-961`. Asserting suite:
`zorphy/test/migration/migrate_v3_test.dart`.

The defect: the archetype inference of the v2 -> v3 codemod inspected an `id`
member's name and type but not its nullability, so a class with `String? id`
(or a `String? get id` getter) migrated to `@ZorphyEntity(principalKey: #id)`.
The v3 generator rejects a nullable principal key
(`HierarchyResolver._principalKeyProblem`), so the very next build failed with
ZORPHY_E001. The same per-class inference also ignored the v2 union-base
marker, so a sealed hierarchy was rewritten variant by variant.

---

## Cycle 1 — RED: nullable-id and union-base cases fail against the pre-fix codemod

**Test-first step.** The regression cases were added to
`zorphy/test/migration/migrate_v3_test.dart` before the codemod was corrected:
a nullable `id` field, a nullable `id` getter, and a v2 union base carrying
`explicitSubTypes:` with variants implementing it.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart`
  → `00:01 +36 -3: Some tests failed.`
  - `v3 codemod — annotations a nullable id getter becomes @ZorphyValue(), not an entity`
  - `v3 codemod — annotations a nullable id field becomes @ZorphyValue(), not an entity`
  - `v3 codemod — annotations an explicitSubTypes union base becomes @ZorphyUnion(), variants become values`

**GREEN step.** `_declaresId` now treats a nullable `id` type
(`TypeAnnotation.question != null`) as not-an-identity, the same way it
already treated a bare type parameter, and `_collectAnnotations` maps a v2
`@Zorphy(explicitSubTypes: ...)` class without a usable identity to
`@ZorphyUnion()` instead of `@ZorphyValue()`.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart`
  → `00:00 +39: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/runtime/v3_codemod_survivors_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:02 +103: All tests passed!`
- `dart format lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart`
  → `Formatted 2 files (0 changed) in 0.06 seconds.`
- `dart analyze lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart`
  → `No issues found!`
