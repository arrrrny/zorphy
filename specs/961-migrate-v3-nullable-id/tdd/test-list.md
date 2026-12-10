# TDD Test List — 961: a nullable id is not a principal key

Feature: the v2 → v3 codemod's per-class archetype inference inspects an `id`
member's nullability and the v2 union-base marker, not only its name and type.
A class whose `id` is nullable migrates to `@ZorphyValue()` (the v3 generator
refuses a nullable principal key with `ZORPHY_E001`), and a v2 union base
carrying `explicitSubTypes:` migrates to `@ZorphyUnion()` instead of being
rewritten variant by variant.

The RED evidence for every row below lives in `tdd/cycle-log.md`.

## Acceptance behaviors → tests

| # | Behavior | Test file | Status |
|---:|---|---|---|
| 1 | A class with a nullable `id` FIELD migrates to `@ZorphyValue()`, never `@ZorphyEntity(principalKey: #id)` | `zorphy/test/migration/migrate_v3_test.dart` (`a nullable id field becomes @ZorphyValue(), not an entity`) | DONE |
| 2 | A class with a nullable `id` GETTER is treated the same way — the check reads the return type, not only a field's type | `zorphy/test/migration/migrate_v3_test.dart` (`a nullable id getter becomes @ZorphyValue(), not an entity`) | DONE |
| 3 | A v2 union base carrying `explicitSubTypes:` becomes `@ZorphyUnion()`, and its variants migrate as values | `zorphy/test/migration/migrate_v3_test.dart` (`an explicitSubTypes union base becomes @ZorphyUnion(), variants become values`) | DONE |

## Not in this PR (named, not silently dropped)

- **A nullable `id` that a subtype narrows to non-nullable.** The codemod judges
  the declaring class only; inferring identity across an inheritance edge would
  need the whole-tree root set to express nullability, which it does not carry.
- **Nullability introduced by a `late`/`required` modifier alone.** Only the
  `?` on the type annotation is read; those modifiers do not make a key nullable.
