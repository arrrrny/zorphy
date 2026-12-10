# Issue #955 — the base descriptor keeps its scalar accessors: TDD cycle log

Feature: `ZorphyEntityDescriptor<T>` must stay source-compatible for a consumer
that reads `principalKeyField` / `principalKeyOf` on the BASE type. 3.3.3 moved
them onto `ZorphySingleKeyDescriptor<T>` in a patch release and broke every
fresh `zuraffa_core 8.0.0-dev.16` consumer at compile time.

Every command was run from the `zorphy_annotation/` package directory.

---

## Cycle 1 — a base-typed caller compiles and reads a scalar identity

The lockstep surface a fresh consumer compiles against: generic functions
typed on `ZorphyEntityDescriptor<T>` calling the scalar accessors. RED is a
COMPILE failure, which is the point: the regression is static, not runtime, so
only a compile of the consumer shape can falsify it.

**RED evidence (commands run):**

```
$ dart test -j 2 test/zorphy_entity_descriptor_test.dart
test/zorphy_entity_descriptor_test.dart:185:25: Error: The getter 'principalKeyField' isn't defined for the type 'ZorphyEntityDescriptor<_Entity>'.
test/zorphy_entity_descriptor_test.dart:202:26: Error: The method 'principalKeyOf' isn't defined for the type 'ZorphyEntityDescriptor<_Entity>'.
00:00 +0 -1: Some tests failed.
dart test -j 2 test/zorphy_entity_descriptor_test.dart → 00:00 +0 -1: Some tests failed.
```

**GREEN:** the `ZorphyScalarKeyAccess` extension on `ZorphyEntityDescriptor<T>`
restores both call sites; a scalar descriptor answers through
`principalKeyFields.single`, a composite one throws a named
`UnsupportedError`.

```
$ dart test -j 2 test/zorphy_entity_descriptor_test.dart
00:00 +2: All tests passed!
dart test -j 2 test/zorphy_entity_descriptor_test.dart → 00:00 +2: All tests passed!
```

---

## Cycle 2 — the lockstep consumer gate fails without the shim

`scripts/check_lockstep_consumer.sh` mints a throwaway package depending on
this checkout's `zorphy_annotation` and compiles the legacy base-descriptor
surface. Run with the shim reverted it must fail; with the shim it must pass.
Both runs below were against the same checkout, the first with the lib change
reverted.

**RED evidence (commands run):**

```
$ bash scripts/check_lockstep_consumer.sh
bin/main.dart:9:17: Error: The method 'principalKeyOf' isn't defined for the type 'ZorphyEntityDescriptor<T>'.
bin/main.dart:13:17: Error: The getter 'principalKeyField' isn't defined for the type 'ZorphyEntityDescriptor<T>'.
bash scripts/check_lockstep_consumer.sh → exit 254: Error: the consumer did not compile.
```

**GREEN:**

```
$ bash scripts/check_lockstep_consumer.sh
OK: a fresh consumer resolves and compiles against zorphy_annotation
bash scripts/check_lockstep_consumer.sh → exit 0: OK.
```

---

## Mutation kill set

`zorphy_entity_descriptor.dart` is a graded file in `zorphy/mutation-scope.xml`,
so every mutant of the shim must die under the zorphy runtime suite. A
single-file sweep of the touched file (11 mutants, elapsed 0:21:26) ended with
zero undetected:

```
$ dart run mutation_test -f all -o <out> <single-file-scope.xml>
Total tests: 11
Undetected Mutations: 0 (0.00%)
Success: true, Quality rating: A
dart run mutation_test → 0 (0.00%) undetected, quality A.
```

The first sweep killed 9/11. Both survivors were `/` → `*` string mutations
inside the shim's error message; asserting the guidance text
(`principalKeyFields / encodeKey / keyDigest`) in
`zorphy/test/runtime/entity_descriptor_base_compat_test.dart` kills them, and a
narrowed re-run confirmed no mutant at that line survives.
