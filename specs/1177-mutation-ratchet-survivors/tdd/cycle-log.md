# Spec 1177 — class_named_constructors survivors: TDD cycle log

Feature: kill the undetected mutants the sweep measures for
`zorphy/lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart`,
honestly (AGENTS.md rule 8) — targeted assertions, never an exclusion.

## Cycle 1 — the survivor report (RED)

The ratchet's run
(https://github.com/arrrrny/zorphy/actions/runs/50099495987) promoted this
file's batch into the scope and the sweep came back with survivors, so it
reverted the promotion. The report names ten survivor blocks — nine distinct
mutants, two of them duplicated in the pasted report:

| Line | Mutant |
|---:|---|
| 25 | `parameter.isFieldFormal &&` -> `\|\|` |
| 26 | `_collectionType(fieldTypes[parameter.name] ?? '') != null` -> `== null` |
| 142 | `requiredPositional.length + optionalPositional.length` -> `-` |
| 146 | `optionalPositional[index - requiredPositional.length]` -> `index + ...` |
| 152 | `isConst && !target.isConst` -> `isConst \|\| !target.isConst` |
| 158 | `if (!_assignableType(...))` -> `if (!(!_assignableType(...)))` |
| 203 | `from == null \|\| to == null` -> `from == null && to == null` |
| 203 | `from == null \|\| to == null` -> `from != null \|\| to == null` |
| 203 | `from == null \|\| to == null` -> `from == null \|\| to != null` |

Per rule 8 each is a missing assertion or a hidden change: the paired test
asserted the happy redirect and two skip paths, but no case made each half of
the warning condition, the positional arithmetic, the constness comparison, the
assignability negation or the null-type rule individually observable.

## Cycle 2 — targeted assertions in the rule 9 pair

`zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart`
gains one case per survivor class, each designed so the mutated operator
changes the EMITTED text (or makes the emitter index past its list) rather than
being masked by an unrelated skip:

- the collection warning is present for a collection field formal and absent
  when exactly one half of its condition holds (a non-collection field formal;
  a plain collection parameter whose field an initializer covers);
- `positionalCount` counts required AND optional positionals, and
  `positionalAt` indexes the optional list past the required one;
- a const redirect to a const target is emitted;
- a wrongly typed forwarded POSITIONAL argument is skipped (the line-158
  check lives in the positional loop);
- a wrongly typed forwarded NAMED argument is skipped;
- a null type is assignable on either side.

**GREEN (pair):**

```text
$ cd zorphy && dart test -j 2 test/emission/polymorphic_class_emitter/class_named_constructors_test.dart
00:01 +13: All tests passed!
```

## Cycle 3 — the sweep detects every survivor-line mutant

The mutation ladder grades this file through its third rung,
`dart test -j 2 test/emission/polymorphic_class_emitter` (emitted by
`scripts/mutation_gate.sh`). A one-file config with the survivor lines
whitelisted (25-26, 142, 146, 152, 158-161, 203) measures 18 mutants on them.

**GREEN (sweep):**

```text
$ cd zorphy && dart run mutation_test -f all -o <out> <one-file config: lines 25-26, 142, 146, 152, 158-161, 203; command `dart test -j 2 test/emission/polymorphic_class_emitter`>
Found 18 mutations in 1 source files!
lib/src/emission/polymorphic_class_emitter/class_named_constructors.dart : 18 mutations
OK: 0/18 (0.00%) mutations were not detected!
Total tests: 18
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Elapsed: 0:02:51.330329
Success: true, Quality rating: A
```

The file's full census (dry run, no tests) measures 53 mutants; the ratchet's
run reported only the survivor lines above, so the remaining mutants were
already detected by the ladder.
