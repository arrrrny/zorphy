# Issue #843 — composite principal keys: TDD cycle log

Feature: `principalKey: [#sellerId, #sku]` — an ORDERED multi-field identity that
the descriptor encodes as a map, validates component-by-component, and digests
canonically without `hashCode`.

Each cycle below is RED first (a command whose output is recorded) then GREEN
(the same command after the smallest change that satisfies it). Every command was
run from the `zorphy/` package directory.

---

## Cycle 1 — the emitted composite `principalKey` getter must be a runtime map

The class emitter composes the root's `principalKey` getter. For a composite
identity it is the ordered field→value map, so the literal cannot be `const`:
its values are instance getters.

**RED evidence (commands run):**

```
$ dart test test/emission/composite_principal_key_test.dart
00:01 +0 -2: encodeKey/validateKey/keyDigest behave under AOT [E]
  Expected: <0>
    Actual: <3>
  the generated composite surface must analyze cleanly:
    error - generated.dart:915:17 - The values in a const map literal must be constant. - non_constant_map_value
    error - generated.dart:916:12 - The values in a const map literal must be constant. - non_constant_map_value
dart test test/emission/composite_principal_key_test.dart → 00:01 +0 -2: Some tests failed.
```

The RED is the point of the AOT probe: a `contains(...)` assertion cannot see
that `const <String, Object?>{'sellerId': sellerId}` is invalid Dart, so the
compile step is what falsifies it.

**GREEN:** `_principalKeyBody` emits `<String, Object?>{…}` (no `const`).

```
$ dart test test/emission/composite_principal_key_test.dart
00:00 +1: encodeKey/validateKey/keyDigest behave under AOT
00:04 +2: All tests passed!
```

---

## Cycle 2 — the scalar accessors leave the composite descriptor

`principalKeyField` / `principalKeyOf` are scalar-only. The generic descriptor
carries `principalKeyFields` plus the encoded-key surface; the scalar accessors
move to `ZorphySingleKeyDescriptor<T>`, so a composite entity's descriptor has
no `principalKeyOf` at all — the issue's "a compile error is the right failure".

**RED evidence (commands run):**

```
$ dart test test/runtime/entity_descriptor_generator_test.dart
00:00 +0 -3: Some tests failed.
  Expected: contains 'final class _ProductDescriptor implements ZorphyEntityDescriptor<Product> {'
    Actual: 'final class _ProductDescriptor implements ZorphySingleKeyDescriptor<Product> {'

$ dart test test/emission/entity_descriptor_test.dart
00:00 +0 -2: a generic algorithm over ZorphyEntityDescriptor<T> round-trips under AOT [E]
  dart compile exe failed:
  bin/main.dart:49:24: Error: The getter 'principalKeyField' isn't defined for the type 'ZorphyEntityDescriptor<T>'.
dart test test/emission/entity_descriptor_test.dart → 00:00 +0 -2: Some tests failed.
```

**GREEN:** the generated registry field and class are typed
`ZorphySingleKeyDescriptor<T>` for a scalar identity; the AOT probe takes the
single-key interface and additionally asserts the new ordered surface
(`principalKeyFields`, `encodeKey`, `validateKey`, `keyDigest`, `keyComponent`).

```
$ dart test test/runtime/entity_descriptor_generator_test.dart
00:16 +59: All tests passed!

$ dart test test/emission/entity_descriptor_test.dart
00:04 +2: All tests passed!
```

---

## Cycle 3 — `zorphy validate` sees the concatenated-String identity

The E006 warning is structural: a scalar `principalKey: #x` whose value
concatenates ≥2 declared fields. The value usually lives on the `_Impl` class
beside the declaration, so a per-class scan misses it.

**RED evidence (commands run):**

```
$ dart test test/validate_test.dart
00:00 +0 -1: ProjectValidator flags a multi-field identity concatenated into one String [E]
  Bad state: No element
  dart:collection                 ListBase.singleWhere
dart test test/validate_test.dart → 00:00 +0 -2: Some tests failed.
```

**GREEN:** the check collects candidate components from the whole UNIT
(declarations and implementations alike) before looking for the key's
initializer or getter body.

```
$ dart test test/validate_test.dart
00:02 +14: All tests passed!
```

---

## Cycle 4 — the parser lowers both annotation shapes to one ordered list

**GREEN (asserted in the same PR):**

```
$ dart test test/runtime/archetype_parser_evaluated_test.dart --plain-name "COMPOSITE principalKey list"
00:05 +1: All tests passed!
```

A scalar `#id` is `['id']`, `[#sellerId, #sku]` keeps declaration order, and the
scalar projection (`principalKey`) of a composite identity is `null` on purpose
— a caller that needs one field must not silently receive half an identity.

---

## Final verification (all commands run from `zorphy/`)

```
$ dart analyze lib
No issues found!

$ dart analyze example/lib
No issues found!

$ dart test -j 2 test/runtime
00:34 +1106: All tests passed!          # after the two expectation updates below

$ dart test -j 2 test/archetypes test/parser test/validator test/validate_test.dart
00:28 +100: All tests passed!

$ dart test -j 2 test/generation test/golden
01:20 +220: All tests passed!

$ dart test -j 2 test/release/wire_capability_matrix_test.dart \
    test/release/mutation_scope_inventory_test.dart \
    test/release/tdd_artifact_gate_test.dart
00:13 +29: All tests passed!

$ dart test test/cli/entity_creator_emission_test.dart
00:01 +5: All tests passed!
```

`dart analyze .` reports 36 findings, all of them in the pre-existing
`test/audit/_golden_matrix_probe.dart` template that requires a generated
audit fixture — none in a file this PR touches.

## What this PR does not do (named, not silently dropped)

- **`zorphy migrate` rewriting `principalKey: #id` → `[#id]`.** The issue lists it
  under *Proposed design*, not under *Acceptance*; the acceptance criteria it
  does name (`validate` flags the anti-pattern) are implemented. The migrator
  rewrite is left to the v3 migrator scope (#825) it belongs to.
- **The 100% mutation gate over `entity_descriptor_generator.dart` /
  `polymorphic_class_emitter.dart`.** Both files are in the adapter `EXCLUDES`
  (`scripts/mutation_gate.sh`), so a change to them does not fire the sweep;
  `polymorphic_patch_emitter.dart` is untouched by this PR, so its scope is
  unchanged. The composite behavior is covered by the descriptor emitter tests
  and the AOT probe instead.
- **`zuraffa_core`'s `ZfaStore` bucket-by-digest / outbox codec tests** are a
  downstream repo, not runnable from here; the descriptor surface they consume
  (`encodeKey` / `keyDigest` / `validateKey`) is proven by the AOT probe, and the
  cross-repo verification belongs to `arrrrny/zuraffa_core` A3.

---

## Review-fixes round (PR #865)

Four behaviour fixes from the automated review. Each RED below was recorded by
reverting the `lib/` change while keeping the new test, then re-running it.

### Cycle 5 — a `$`-bearing component is escaped in the composite key map

The map KEY is a string literal (`'$price': $price`): unescaped, `$price`
interpolates an undefined identifier.

**RED evidence (commands run):**

```
$ dart test test/emission/dollar_field_name_escape_test.dart
00:10 +2 -3: zorphy#534 — a $-bearing field name is escaped everywhere the emitted literals carry the escaped form [E]
  Expected: contains '\'\\$price\': $price'
00:10 +2 -3: zorphy#534 — a $-bearing field name is escaped everywhere the composed library compiles clean under --fatal-infos [E]
  error - emitted.dart:636:7 - Undefined name 'price'. Try correcting the name to one that is defined, or defining the name. - undefined_identifier
dart test test/emission/dollar_field_name_escape_test.dart → 00:12 +2 -3: Some tests failed.
```

**GREEN:** `_principalKeyBody` uses `dartStringLiteral(key)` for the key slot.

```
$ dart test test/emission/dollar_field_name_escape_test.dart
00:14 +3: All tests passed!
```

### Cycle 6 — ZORPHY_E006 reads interpolations, not literal text

**RED evidence (commands run):**

```
$ dart test test/validate_test.dart
00:00 +53 -2: ProjectValidator literal text in the key expression is not a field reference [E]
  Expected: empty
  Actual: WhereIterable<ValidationFinding>:[...]
dart test test/validate_test.dart → 00:00 +53 -2: Some tests failed.
```

**GREEN:** `_concatenationParts` walks only `InterpolationExpression`s.

### Cycle 7 — `keyDigest` tags null distinctly from the text `'~null'`

**RED evidence (commands run):**

```
$ dart test test/emission/composite_principal_key_test.dart
01:01 +1 -1: encodeKey/validateKey/keyDigest behave under AOT [E]
  Expected: <0>
    Actual: <255>
  Bad state: FAILED: the digest is length-prefixed, name-bound and canonical
dart test test/emission/composite_principal_key_test.dart → 01:01 +1 -1: Some tests failed.
```

**GREEN:** `_keySegmentBody` encodes `~` for null and `=` for a value.

```
$ dart test test/emission/composite_principal_key_test.dart
00:59 +2: All tests passed!
```

### Cycle 8 — a repeated key component is rejected

**RED evidence (commands run):**

```
$ dart test test/runtime/entity_config_test.dart test/runtime/hierarchy_resolver_evaluated_test.dart
00:00 +10 -1: test/runtime/entity_config_test.dart: ... a repeated component is rejected, not folded into the list [E]
  Expected: throws <Instance of 'ArgumentError'>
    Actual: <Closure: () => List<String>>
00:17 +98 -3: test/runtime/hierarchy_resolver_evaluated_test.dart: diagnostics E001 fires when a principal key component repeats [E]
dart test … → 00:24 +118 -3: Some tests failed.
```

**GREEN:** `EntityConfig.principalKeyFields` throws `ArgumentError` and the
resolver reports E001 for a repeated component.

```
$ dart test -j 2 test/validate_test.dart test/runtime/entity_config_test.dart \
    test/runtime/hierarchy_resolver_evaluated_test.dart \
    test/runtime/entity_descriptor_generator_test.dart \
    test/cli/entity_creator_emission_test.dart
00:25 +126: All tests passed!
```

---

## Cycle 9 (zorphy#997) — the composite identity is a TYPED record, not a map

`ZorphyEntityBase<Id>` was parameterized with `Map<String, Object?>`, so every
`K`-keyed API accepted a partial key. The contract test now asserts the
generated `typedef CatalogItemKey = ({String sellerId, String? sku});`, the
`ZorphyEntityBase<CatalogItemKey>` base, the typed `decodeKey`, the
`CatalogItemFields.key` predicates (required named `equals`), and the
`MockData.single(key:)` pin. The key typedef's components are emitted as NAMED
record fields, so the first emission (a bare `(String sellerId, String? sku)`
tuple) is a real RED: the record is positional, the literal is named.

**RED evidence (commands run):**

```
$ dart test test/emission/entity_descriptor_test.dart
00:01 +17 -1: a generic algorithm over ZorphyEntityDescriptor<T> round-trips under AOT [E]
  error - generated.dart:1322:35 - The getter 'sellerId' isn't defined for the type 'CatalogItemKey'. - undefined_getter
  error - generated.dart:9286:52 - The getter 'sellerId' isn't defined for the type 'CatalogItemKey'. - undefined_getter
  error - generated.dart:9960:23 - The argument type '({String sellerId, String? sku})' can't be assigned to the parameter type 'CatalogItemKey'. Expected 2 positional arguments, but got 0 instead. - argument_type_not_assignable
dart test test/emission/entity_descriptor_test.dart → 01:02 +17 -1: Some tests failed.
```

The RED is only visible to the AOT/analyzer probe: a text `contains` of the
typedef line would have accepted the positional tuple.

**GREEN:** `_keyTypeDef` emits `({<type> <name>, …})` through a verbatim
`TypeReference`, and the nullable component's decode check is spelled
`x != null && x is! T` (an `is! T?` branch makes the `x == null` arm dead code,
which `--fatal-infos` rejects).

```
$ dart test test/emission/composite_principal_key_test.dart
00:00 +1: the composite descriptor emits the key surface, not the scalar one
00:06 +2: All tests passed!
```
