# TDD Cycle Log — 458: declared_type_text.dart mutation coverage

Scope: `zorphy/lib/src/parser/declared_type_text.dart` only.

## Cycle 1 — unmodified baseline

```bash
dart run mutation_test -f xunit -o .dart_tool/declared-type-text-baseline \
  .dart_tool/declared-type-text-mutation.xml
```

```text
Found 11 mutations in 1 source files!
Total tests: 11
Undetected Mutations: 9 (81.82%)
Timeouts: 0
Not covered by tests: 0
```

The low score produced exit 255 after the report was written. The source was
restored normally.

## Cycle 2 — **RED evidence** and real getter defect

Added real analyzer-resolved fixtures for valid types, nested invalid type
arguments, class/mixin/extension/enum fields and getters, constructor parameters,
and null-library fallback. Concrete getters failed source recovery:

```bash
cd zorphy && dart test -j 2 test/runtime/declared_type_text_evaluated_test.dart \
  --plain-name 'source recovery covers mixin, extension, and enum declarations'
```

```text
00:00 +0 -1: source recovery covers mixin, extension, and enum declarations [E]
  Expected: 'Missing'
    Actual: 'InvalidType Function()'
00:00 +0 -1: Some tests failed.
```

Command result: `cd zorphy && dart test -j 2 test/runtime/declared_type_text_evaluated_test.dart --plain-name 'source recovery covers mixin, extension, and enum declarations'` → `00:00 +0 -1: Some tests failed.`

The analyzer AST represents concrete getters as `MethodDeclaration` nodes with
`isGetter == true`; `_typeAt` only handled `GetterDeclaration`. The same source
file now handles getter-form methods and returns their declared return type.

## Post-test sweep 1

The first final sweep killed **17/18** mutants. The survivor inverted the
experimental `GetterDeclaration` offset check. Analyzer 14's parser and element
builder never construct that node for source declarations; ordinary and abstract
getters both use `MethodDeclaration` with `isGetter == true`. The unreachable
branch was removed rather than allowlisted, while the tested method-form getter
recovery remains.

## Cycle 3 — GREEN and mutation verification

The focused suite passes **6/6 tests**.

```bash
dart run mutation_test -f xunit -o .dart_tool/declared-type-text-final-simplified \
  .dart_tool/declared-type-text-mutation.xml
```

```text
Found 16 mutations in 1 source files!
OK: 0/16 (0.00%) mutations were not detected!
Total tests: 16
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **538 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, shell syntax, and diff checks: clean.
