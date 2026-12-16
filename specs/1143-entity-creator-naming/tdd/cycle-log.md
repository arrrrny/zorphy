# Cycle Log — 1143: name the entity-creator creation extension for its role

Append-only evidence. One entry per red-green-refactor cycle.

Recorded 2026-12-16. Follow-up to arrrrny/zorphy#1116 (which split
`entity_creator` into modules).

---

## Cycle 1 — the creation extension carried the mechanical `Impl` suffix

**Test-first step.** The rule is mechanical and already gated: rule 8 of the
package's contributor rules bans a name that describes the mechanism
(`*Impl`) instead of the role, and `scripts/check_class_names.sh` is the gate
that enforces it. The RED step is that gate failing on the file this cycle
fixes, reproduced by restoring the pre-rename identifier in
`zorphy/lib/src/cli/entity_creator/creation_helpers.dart`.

**RED evidence (commands run, outputs excerpted):**

- `bash scripts/check_class_names.sh`
  → `CLASS_NAME zorphy/lib/src/cli/entity_creator/creation_helpers.dart:69`
  → `Impl class/file naming policy violated.`

**GREEN step.** Renamed the private extension
`_EntityCreatorCreationImpl` → `_EntityCreatorCreation` in
`zorphy/lib/src/cli/entity_creator/creation_helpers.dart` (its only
declaration and every call site in the split `entity_creator` modules), so the
name states the role the extension plays — the creation step of the entity
creator — and no longer names its mechanism.

**GREEN evidence:**

- `bash scripts/check_class_names.sh`
  → `Class and file naming gate passed.`
- `cd zorphy && dart analyze --fatal-infos`
  → `No issues found!`
- `cd zorphy && dart test -j 2 test/cli`
  → `All tests passed!` (271 tests)

**Why this is a fix and not a style choice.** The `version_sync` job has been
red on `master` since the #1116 split: the naming gate fails closed, so a
mechanism-named type blocks every PR's merge queue, not just its own.
