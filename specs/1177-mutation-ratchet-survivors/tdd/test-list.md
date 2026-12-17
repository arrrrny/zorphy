# Spec 1177 — test list

Feature: one targeted assertion per surviving mutant of
`zorphy/lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart`,
in its `AGENTS.md` rule 9 pair, without touching the manifest, the backlog or
any exclusion. The RED/GREEN evidence is in `tdd/cycle-log.md`; the
requirement it answers is `spec.md`.

## Mutants → tests

| # | Line | Mutant | Test |
|---:|---:|---|---|
| 1 | 25 | `parameter.isFieldFormal &&` → `\|\|` | `a non-collection field formal carries no collection warning`, `a plain collection parameter carries no collection warning` |
| 2 | 26 | `_collectionType(...) != null` → `== null` | `a collection field formal carries the collection warning`, `a non-collection field formal carries no collection warning` |
| 3 | 142 | `requiredPositional.length + optionalPositional.length` → `-` | `positionalCount counts required and optional positionals` |
| 4 | 146 | `optionalPositional[index - requiredPositional.length]` → `index + ...` | `positionalAt offsets optional positionals by the required count` |
| 5 | 152 | `isConst && !target.isConst` → `isConst \|\| !target.isConst` | `a const redirect to a const target is emitted` |
| 6 | 158 | `if (!_assignableType(...))` → `if (!(!_assignableType(...)))` | `a redirect forwarding an argument of the wrong type is skipped` |
| 7 | 203 | `from == null \|\| to == null` → `from == null && to == null` | `an untyped argument is assignable to a typed target parameter` |
| 8 | 203 | `from == null \|\| to == null` → `from != null \|\| to == null` | `an untyped argument is assignable to a typed target parameter`, `a typed argument is assignable to an untyped target parameter` |
| 9 | 203 | `from == null \|\| to == null` → `from == null \|\| to != null` | `a typed argument is assignable to an untyped target parameter` |

All tests live in
`zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart`.

## Not in this PR (named, not silently dropped)

- **A source change.** Every survivor is a missing assertion; the emitted
  behavior was already correct, so no shape change was needed.
- **A manifest, backlog, weights or exclusion change.** The file is already
  declared in `zorphy/mutation-scope.xml`; none was touched.
