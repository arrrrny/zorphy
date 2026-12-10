# Issue #962 — follow-up on the descriptor shim review findings: TDD cycle log

Feature: the `ZorphyScalarKeyAccess` source-compatibility shim added by #958
names its failure modes, is deprecated toward the composite-safe surface, and
documents its static resolution; `scripts/check_lockstep_consumer.sh` reads the
annotation's SDK floor instead of hardcoding a copy.

Every command was run from the `zorphy_annotation/` or `zorphy/` package
directory named in its transcript, inside the `/tmp` clone of `arrrrny/zorphy`
on `fix/issue-962`.

---

## Cycle 1 — the shim's failure modes are named, not raw TypeErrors

The shim reduced every non-scalar identity to the composite branch and read the
key through `getValue!` / `as Object`. An EMPTY identity therefore read as
"composite principal key ()", a field without an extractor crashed with
`Null check operator used on a null value`, and a null value with
`type 'Null' is not a subtype of type 'Object' in type cast` — none of them
naming what is actually wrong. The tests assert the named errors.

**RED evidence (commands run):**

```
$ cd zorphy_annotation && dart test -j 2 test/zorphy_entity_descriptor_test.dart
00:00 +2 -1: shim failure modes (issue #962) an empty identity is named as empty, never composite [E]
  Expected: throws <Instance of 'UnsupportedError'> with `message`: contains 'no principal key' and `message`: not contains 'composite'
    Actual: <Closure: () => Field<_Entity, Object?>>
     Which: threw UnsupportedError:<Unsupported operation: _Entity has a composite principal key (); use principalKeyFields / encodeKey / keyDigest instead of principalKeyField.>
00:00 +2 -2: shim failure modes (issue #962) a null identity value is refused by name, not a TypeError [E]
  Expected: throws <Instance of 'UnsupportedError'> with `message`: contains 'id' and `message`: contains 'null'
    Actual: <Closure: () => Object>
     Which: threw _TypeError:<type 'Null' is not a subtype of type 'Object' in type cast>
00:00 +2 -3: shim failure modes (issue #962) an identity field without a value extractor is refused by name [E]
  Expected: throws <Instance of 'UnsupportedError'> with `message`: contains 'extractor'
    Actual: <Closure: () => Object>
     Which: threw _TypeError:<Null check operator used on a null value>
00:00 +2 -3: Some tests failed.

Failing tests:
  test/zorphy_entity_descriptor_test.dart: shim failure modes (issue #962) a null identity value is refused by name, not a TypeError
  test/zorphy_entity_descriptor_test.dart: shim failure modes (issue #962) an empty identity is named as empty, never composite
  test/zorphy_entity_descriptor_test.dart: shim failure modes (issue #962) an identity field without a value extractor is refused by name
dart test -j 2 test/zorphy_entity_descriptor_test.dart → 00:00 +2 -3: Some tests failed.
```

**GREEN:** the extension splits the empty identity from the composite one, and
`principalKeyOf` raises a named `UnsupportedError` for a missing extractor or a
null value:

```
$ cd zorphy_annotation && dart test -j 2 test/zorphy_entity_descriptor_test.dart
00:00 +4: shim failure modes (issue #962) an identity field without a value extractor is refused by name
00:00 +5: All tests passed!
dart test -j 2 test/zorphy_entity_descriptor_test.dart → 00:00 +5: All tests passed!
```

The two shim members also carry `@Deprecated` (toward `principalKeyFields` /
`encodeKey` / `keyDigest`) and the extension documents that it resolves on the
static type. `zorphy_annotation` still analyzes clean:

```
$ cd zorphy_annotation && dart analyze
Analyzing zorphy_annotation...
No issues found!
```

---

## Cycle 2 — the runtime kill set covers the new branches

`zorphy_entity_descriptor.dart` is a graded file in `zorphy/mutation-scope.xml`
and its kill set is `zorphy/test/runtime/entity_descriptor_base_compat_test.dart`.
The empty-identity and null-value cases were added there so the new branches and
their message text are observable under the zorphy runtime suite.

**RED evidence (commands run):**

```
$ cd zorphy && dart test -j 2 test/runtime/entity_descriptor_base_compat_test.dart
00:00 +2 -1: an empty identity is named as empty, never composite [E]
  Expected: throws <Instance of 'UnsupportedError'> with `message`: contains 'no principal key' and `message`: not contains 'composite'
    Actual: <Closure: () => Field<_Entity, Object?>>
     Which: threw UnsupportedError:<Unsupported operation: _Entity has a composite principal key (); use principalKeyFields / encodeKey / keyDigest instead of principalKeyField.>
00:00 +2 -2: a null identity value is refused by name, not a TypeError [E]
  Expected: throws <Instance of 'UnsupportedError'> with `message`: contains 'id' and `message`: contains 'null'
    Actual: <Closure: () => Object>
     Which: threw _TypeError:<type 'Null' is not a subtype of type 'Object' in type cast>
00:00 +2 -2: Some tests failed.

Failing tests:
  test/runtime/entity_descriptor_base_compat_test.dart: a null identity value is refused by name, not a TypeError
  test/runtime/entity_descriptor_base_compat_test.dart: an empty identity is named as empty, never composite
dart test -j 2 test/runtime/entity_descriptor_base_compat_test.dart → 00:00 +2 -2: Some tests failed.
```

**GREEN:**

```
$ cd zorphy && dart test -j 2 test/runtime/entity_descriptor_base_compat_test.dart
00:00 +3: a null identity value is refused by name, not a TypeError
00:00 +4: All tests passed!
dart test -j 2 test/runtime/entity_descriptor_base_compat_test.dart → 00:00 +4: All tests passed!
```

The legacy surface this file pins is deliberately deprecated, so the file
carries a reasoned `// ignore_for_file: deprecated_member_use`.

---

## Cycle 3 — the consumer gate follows the annotation's SDK floor

`scripts/check_lockstep_consumer.sh` copied `sdk: ">=3.13.0 <4.0.0"` from the
annotation's pubspec into its throwaway consumer. A hardcoded copy silently
tests the wrong SDK when the package's floor moves. The script now reads the
constraint and refuses to run without it.

**RED evidence (before the change, the copy had already drifted from the
source of truth by construction):**

```
$ grep -n 'sdk:' scripts/check_lockstep_consumer.sh
31:  sdk: ">=3.13.0 <4.0.0"          # a literal copy, not a read
$ sed -n 's/^[[:space:]]*sdk:[[:space:]]*//p' zorphy_annotation/pubspec.yaml | head -1 | tr -d '"'
>=3.13.0 <4.0.0
```

**GREEN:** no `sdk:` literal remains in the script; the value is read from the
pubspec, printed with the resolve, and a drifted source flows straight through:

```
$ grep -n 'sdk' scripts/check_lockstep_consumer.sh
28:  sed -n 's/^[[:space:]]*sdk:[[:space:]]*//p' "$ROOT_DIR/zorphy_annotation/pubspec.yaml" \
42:  sdk: "$SDK_CONSTRAINT"
$ bash scripts/check_lockstep_consumer.sh
== resolving the fresh consumer (SDK >=3.13.0 <4.0.0)
...
OK: a fresh consumer resolves and compiles against zorphy_annotation
$ # drift check: the same read against a copy with a bumped floor
drifted pubspec SDK -> >=3.14.0 <4.0.0
real pubspec SDK    -> >=3.13.0 <4.0.0
```
