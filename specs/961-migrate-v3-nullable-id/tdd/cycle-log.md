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

---

## Cycle 2 (#966) — RED: alias-nullable id and mixed-archetype hierarchy cases fail

**Test-first step.** The follow-up review findings on `arrrrny/zorphy#964`
(zorphy #966) were added to `zorphy/test/migration/migrate_v3_test.dart`
before the codemod was corrected:

- `typedef Id = String?;` with `Id get id;` (and an alias chain) still
  selected `@ZorphyEntity(principalKey: #id)`: `_declaresId` only inspected
  the literal `?` token written at the `id` declaration.
- A linked hierarchy mixing a nullable-id base with a non-null-id child
  migrated class by class, producing a `@ZorphyValue()`/`@ZorphyUnion()` base
  under a `@ZorphyEntity` child that the resolver rejects with ZORPHY_E002.

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart`
  → `00:00 +43 -4: Some tests failed.`
  - `v3 codemod — annotations a nullable typedef alias id becomes @ZorphyValue(), not an entity`
    → `Expected: contains '@ZorphyValue()'` / `Actual: '@ZorphyEntity(principalKey: #id)\n'`
  - `v3 codemod — annotations a nullable typedef alias resolves through an alias chain`
    → `Expected: contains '@ZorphyValue()'` / `Actual: '@ZorphyEntity(principalKey: #id)\n'`
  - `v3 codemod — annotations a hierarchy mixing a nullable base id and a non-null child id does not migrate to mixed archetypes`
    → `Expected: not contains '@ZorphyEntity'`
  - `v3 codemod — annotations a union base with a non-null child id keeps the hierarchy non-entity`
    → `Expected: an object with length of <1>` / `Actual: _StringAllMatchesIterable:[]`

**GREEN step.** `_isNullable` now resolves the unit's top-level
`typedef Name = Type;` aliases (transitively, cycle-safe) before deciding
nullability, and `_declaresId` receives that alias map. Classification moved
from per-class to per linked hierarchy: `_entityClasses` builds components
over the classes the resolver can link (locally annotated classes plus the
whole-tree `knownTypes`/`knownEntityRoots`, joined by `inheritanceEdges`) and
keeps a component as entities only when every member has a usable identity.
`@ZorphyUnion` lowers to the value archetype, so Union/Value members may
share a hierarchy; only entity-vs-value mixes are rejected. A mirrored
asserting test, `zorphy/test/migration/v3_codemod_test.dart`, was added for
the source (AGENTS.md rule 9).

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart`
  → `00:00 +47: All tests passed!`
- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart test/runtime/v3_codemod_survivors_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:02 +116: All tests passed!`
- `dart format --output=none --set-exit-if-changed lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `Formatted 3 files (0 changed) in 0.06 seconds.` (exit 0)
- `dart analyze lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `No issues found!`

---

## Cycle 3 (#968 review) — RED: sealed hierarchy, non-node intermediate and generic alias cases fail

**Test-first step.** The follow-up review findings on `arrrrny/zorphy#968`
were added to `zorphy/test/migration/migrate_v3_test.dart` (mirrored in
`zorphy/test/migration/v3_codemod_test.dart`) before the codemod was
corrected:

- `@ZorphySealed` always lowers to `@ZorphyUnion()` (the value archetype),
  but the component test only checked `hasId` — a sealed base with a usable
  `id` kept its child an entity (ZORPHY_E002 mix).
- `link()` connected only names already in `nodes`, while the v3 resolver
  links a class to its NEAREST annotated ancestor across the full supertype
  chain — an unannotated intermediate split one hierarchy into two components.
- `_isNullable` followed an alias only when the use site had no type
  arguments, so `typedef Nullable<T> = T?;` used as `Nullable<String> id`
  was read as non-nullable (ZORPHY_E001).

**RED evidence (commands run, output excerpted):**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `00:01 +53 -8: Some tests failed.`
  - `v3 codemod — annotations a nullable generic typedef alias id is a value`
  - `v3 codemod — annotations a generic typedef alias resolves nullability through its argument substitution`
  - `v3 codemod — annotations a sealed base with a non-null id demotes the whole hierarchy`
  - `v3 codemod — annotations a hierarchy links through an unannotated intermediate class`
  - `V3Codemod.entityRootsIn a nullable generic typedef alias is not an entity root`
  - `V3Codemod.entityRootsIn a generic typedef alias substitutes its argument before deciding nullability`
  - `V3Codemod.transform hierarchy classification a sealed base is a value member, so it demotes the hierarchy`
  - `V3Codemod.transform hierarchy classification a hierarchy links through an unannotated intermediate`

**GREEN step.** `_entityClasses` forces a locally `@ZorphySealed` node to
`hasId = false`; `link()` contracts non-node intermediates by walking their
supertypes to the nearest node ancestors; `_isNullable` expands aliases with
their use-site type arguments substituted into an environment (cycle-safe
through `maxAliasDepth`), and `_typedefsIn` now carries each alias's
type-parameter names.

**GREEN evidence.**

- `cd zorphy && dart test -j 2 test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `00:02 +61: All tests passed!`
- `cd zorphy && dart test -j 2 test/runtime/v3_codemod_survivors_test.dart test/runtime/migrate_v3_runner_test.dart`
  → `00:02 +64: All tests passed!`
- `dart format --output=none --set-exit-if-changed lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `Formatted 3 files (0 changed)` (exit 0)
- `dart analyze lib/src/migration/v3_codemod.dart test/migration/migrate_v3_test.dart test/migration/v3_codemod_test.dart`
  → `No issues found!`
