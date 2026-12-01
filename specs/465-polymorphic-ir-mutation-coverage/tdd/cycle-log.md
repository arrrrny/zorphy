# TDD Cycle Log — 465: polymorphic_ir.dart mutation coverage

Scope: `zorphy/lib/src/parser/polymorphic_ir.dart` only. No production source
change is required; this increment adds direct evaluated tests and the aggregate
scope entry.

## Cycle 1 — unmodified baseline

The baseline sweep runs `polymorphic_ir.dart` against the pre-existing runtime
suite only (`archetype_parser_evaluated_test.dart` +
`plugin_context_evaluated_test.dart`); the new focused test file is absent. It
generated **7 mutants** and left **4 undetected (57.14%)** — the RED evidence
this increment exists to remove.

```bash
dart run mutation_test -f xunit -o .dart_tool/polymorphic-ir-baseline \
  .dart_tool/polymorphic-ir-baseline-scope.xml
```

```text
Found 7 mutations in 1 source files!
FAILED: 4/7 (57.14%) mutations were not detected!
Total tests: 7
Undetected Mutations: 4 (57.14%)
Timeouts: 0
Not covered by tests: 0
```

The four survivors, named by source line:

- `L206` `emitsQuestionMark` — `isNullable && !suppressQuestionMark` (`&&`→`||`);
- `L589` `rootFor` — `root.cleanName == cleanName` (`==`→`!=`);
- `L602` `nodeFor` — `direct != null` guard (`!=`→`==`);
- `L604` `nodeFor` — `node.className == className` (`==`→`!=`).

## Cycle 2 — GREEN and mutation verification

The focused suite passes **19/19 tests** (18 original + the `copyWith` root-keep
asymmetry pin) and covers enum contracts, diagnostic rendering, field/node
defaults, value records, `copyWith` sentinel behavior, and graph lookup/error
aggregation. The final format-aware sweep generated **7 mutants** and killed
**7/7**, with zero undetected, timeout, and not-covered results — the four
baseline survivors above are now killed.

```bash
dart run mutation_test -f xunit -o .dart_tool/polymorphic-ir-final \
  .dart_tool/polymorphic-ir-mutation.xml
```

```text
Found 7 mutations in 1 source files!
OK: 0/7 (0.00%) mutations were not detected!
Total tests: 7
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **623 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.
