# TDD Cycle Log — 1173: the v3.9.6 release gate's red tests

Scope: the module decomposition of three sources over the 350-LOC ceiling, the
two missing `specs/*/tdd/test-list.md` backfills, and the named runtime test
that was reported red at release time but does not reproduce here.

Files: `zorphy/lib/src/emission/polymorphic_class_emitter/{class_constructors
,class_named_constructors}.dart`, `zorphy/lib/src/parser/hierarchy_resolver/
{node_reader,node_reader_fields}.dart`, `zorphy/lib/src/parser/polymorphic_ir/
{node_ir,user_member_ir}.dart`, the two backfilled test lists, and the paired
`zorphy/test/emission/polymorphic_class_emitter/class_named_constructors_test.dart`.

## Cycle 1 — RED: the release tests fail on master

The three `test/release/` tests were run against the unmodified tree
(`origin/master`, `d5deff2d`).

```bash
cd zorphy
dart test -j 2 test/release/module_size_test.dart
```

**RED evidence:**

  → `00:00 +0 -1: Some tests failed.`

```text
Expected: empty
  Actual: [
            'zorphy/lib/src/emission/polymorphic_class_emitter/class_constructors.dart: 531',
            'zorphy/lib/src/parser/hierarchy_resolver/node_reader.dart: 521',
            'zorphy/lib/src/parser/polymorphic_ir/node_ir.dart: 355'
          ]
#1026 decomposes the nine monoliths to <= 350 LOC per file; these grew back:
```

```bash
cd zorphy
dart test -j 2 test/release/tdd_backfill_completeness_test.dart
```

**RED evidence:**

  → `00:01 +0 -1: TDD backfill completeness (issue #392, scope B) every specs/*/ carries a tdd/test-list.md [E]`

```text
  Expected: empty
    Actual: ['1169-value-named-constructors', '1167-value-descriptor']
    specs/*/ without tdd/test-list.md: 1169-value-named-constructors, 1167-value-descriptor — every feature spec needs a backfilled test list
```

## Cycle 2 — the named runtime test does not reproduce

The issue names
`test/runtime/declared_type_text_evaluated_test.dart: valid types use the
analyzer display string` as the failing runtime test. On this host it is green
on the unmodified tree, with the locked analyzer and with the newest one the
constraint admits:

```bash
cd zorphy
dart test -j 2 test/runtime/declared_type_text_evaluated_test.dart
# → 00:08 +6: All tests passed!

dart test -j 2 test/runtime
# → 01:04 +1301: All tests passed!

dart pub upgrade analyzer   # analyzer 14.7.0 -> 14.8.0, _fe_analyzer_shared 111 -> 112
dart test -j 2 test/runtime/declared_type_text_evaluated_test.dart
# → 00:10 +6: All tests passed!
```

No speculative change is made for it: the test, the source it reads
(`declared_type_text.dart`) and the analyzer display string are all green in
both resolutions, and the full runtime scope exits `0`.

## Cycle 3 — GREEN: module size and TDD backfill

The three oversized modules were decomposed along their existing part
boundaries:

- `class_constructors.dart` (531) → `class_constructors.dart` (332) +
  `class_named_constructors.dart` (205), the latter with its paired asserting
  test;
- `node_reader.dart` (521) → `node_reader.dart` (323) + the named-constructor
  readers moved into `node_reader_fields.dart` (323);
- `node_ir.dart` (355) → `node_ir.dart` (338) + `isComputedMember` moved into
  `user_member_ir.dart` as an extension.

The two missing test lists were backfilled from their spec's own cycle logs
(`specs/1167-value-descriptor`, `specs/1169-value-named-constructors`).

```bash
cd zorphy
dart test -j 2 test/release/module_size_test.dart
# → 00:00 +1: All tests passed!

dart test -j 2 test/emission/polymorphic_class_emitter/class_named_constructors_test.dart \
  test/release/tdd_backfill_completeness_test.dart
# → 00:03 +7: All tests passed!
```

## Cycle 4 — GREEN: the fast mutation scope

```bash
cd zorphy
dart test -j 2 test/release/mutation_scope_guard_test.dart
# → 03:52 +3: All tests passed!
```

The scope's own `dart test -j 2 test/runtime` step (inside the guard) exits
`0` over 1301 tests.

The full `zorphy` suite is deferred to the merge gate (sliced per the fleet
brief, forklift#1184).
