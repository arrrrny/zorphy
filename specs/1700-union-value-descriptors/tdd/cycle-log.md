# Cycle log — #1700 union value descriptors

Feature: emit a static `ZorphyValueDescriptor<T>` on every non-generic value
and union member, including `@ZorphyUnion` roots (arrrrny/zorphy#1700).
Branch `feat/issue-1700`, head `f8f39a78`.

**RED evidence (commands run, output excerpted):**

Both reds were reproduced with the lib fix reverted to the parent commit
(7784ef5d, the test-only commit) and the #1700 tests present, so the red is
this PR's own emitter behavior, not an assumption.

### 1. runtime descriptor slice

- `dart test test/runtime/entity_descriptor_generator_test.dart -n 'union hierarchy gets a value descriptor'` → `00:00 +0 -1: Some tests failed.`

```
Expected: equals ['$Status', '$Idle', '$Busy'] unordered
  Actual: _CompactKeysIterable<String>:[]
   Which: has too few elements (0 < 3)

  test/runtime/entity_descriptor_generator_test.dart 680:9
00:00 +0 -1: Some tests failed.
```

The new #1700 runtime test fails on the pre-fix emitter: the union root and
variants emit no descriptor (0 of 3) while the test already expected 3. The
runtime test was updated in 7784ef5d; the emitter exclusion (`!node.isUnion`
in `_emittable`) is what still had to go.

### 2. generation e2e slice

- `dart test test/generation/issue_231_v3_union_e2e_test.dart -n '1700'` → `01:03 +0 -1: Some tests failed.`

```
Expected: contains 'static const ZorphyValueDescriptor<AsyncStatus> descriptor'
  Actual: <regenerated part ... static const ZorphySingleKeyDescriptor<Notification> descriptor ...>
   Which: does not contain 'static const ZorphyValueDescriptor<AsyncStatus> descriptor'

  test/generation/issue_231_v3_union_e2e_test.dart 98:7
01:03 +0 -1: Some tests failed.
```

The regenerated example part carried the entity descriptor but not the union
root's value descriptor, because `_emittable` still excluded union roots.

## GREEN evidence (after the fix)

- `dart test test/runtime/entity_descriptor_generator_test.dart` → 28/28 pass (incl. the new #1700).
- `dart test test/generation/issue_231_v3_union_e2e_test.dart` → 7/7 pass.
- `dart test test/emission/entity_descriptor_generator/type_helpers_test.dart` → 16/16 (the stale :207 flipped to the new behavior).

Sliced: descriptor unit/e2e/runtime slices only; full suite deferred to the merge gate.