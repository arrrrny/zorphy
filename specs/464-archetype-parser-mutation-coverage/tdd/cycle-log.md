# TDD Cycle Log — 464: archetype_parser.dart mutation coverage

Scope: `zorphy/lib/src/parser/archetype_parser.dart` only.

## Cycle 1 — analyzer-backed RED evidence

**RED evidence (unnamed factory normalization):**

```bash
dart test -j 2 test/runtime/archetype_parser_evaluated_test.dart
```

```text
→ 00:00 +7 -4: Some tests failed.
Expected: ['network', 'timeout']
Actual: ['network', 'timeout', 'new']
Expected: an object with length of <1>
Actual: an object with length of <0>
```

Analyzer 14 reports an unnamed constructor name as `new`, while
`classMemberBodies` and `ZorphyUserMemberIr` use `''`. The parser now normalizes
`new` to `''` for user members and skips unnamed redirecting factories when
building variant factories.

The focused suite passes **17/17 tests** after the fix.

## Cycle 2 — mutation verification

The analyzer-backed baseline generated **65 mutants** and killed **65/65**, with
zero undetected, timeout, and not-covered results.

```bash
dart run mutation_test -f xunit -o .dart_tool/archetype-parser-baseline \
  .dart_tool/archetype-parser-mutation.xml
```

```text
Found 65 mutations in 1 source files!
OK: 0/65 (0.00%) mutations were not detected!
Total tests: 65
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

The final confirmation sweep also kills **65/65 mutants**, with zero undetected,
timeout, and not-covered results.

```bash
dart run mutation_test -f xunit -o .dart_tool/archetype-parser-final \
  .dart_tool/archetype-parser-mutation.xml
```

```text
Found 65 mutations in 1 source files!
OK: 0/65 (0.00%) mutations were not detected!
Total tests: 65
Undetected Mutations: 0 (0.00%)
Timeouts: 0
Not covered by tests: 0
Success: true, Quality rating: A
```

## No-regression checks

- runtime suite: **605 tests passed**;
- annotation suite: **147 tests passed**;
- mutation gate suite: **13 tests passed**;
- touched source/test analyzer, formatter, and diff checks: clean.
