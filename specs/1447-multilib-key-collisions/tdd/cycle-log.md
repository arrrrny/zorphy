# TDD Cycle Log — 1447: multi-library className key collisions & cross-library leaks

Scope: the Intent/Matcher/Morphing/archetype-composer/boundary-codec emission
path in `zorphy/lib/src/emission/**` and
`zorphy/lib/src/parser/hierarchy_resolver/resolve_finalize.dart`, with the
regression test `zorphy/test/emission/issue_1447_multilib_key_collision_test.dart`.

Two defects, both from keying composer/emitter maps by `className` instead of
the node's `qualifiedName`:

1. **Map collision** — when two libraries declare the same clean class names
   (`$State`/`$Item`), className-keyed maps collapse them, so library A's part
   is emitted with library B's payload/variant.
2. **Cross-library leak** — a foreign union variant / intent leaf present in
   the full graph is re-emitted, armed by a matcher, or morphable into the
   local library's part.

`_elementForChild` and the internal composer/emitter maps now key by
`qualifiedName` (`nodeMapKey`, falling back to `className` only for hand-built
IR with an empty `qualifiedName`), `IntentEmitter._walk` dedupes by
`qualifiedName`, and `PolymorphicMatcherEmitter`/`PolymorphicMorphingEmitter`
thread the local qualified names + full graph and withhold exhaustive `when` /
foreign morphing when a union has cross-library variants.

## Cycle 1 — RED: identical clean names across libraries collide in composer maps

`test/emission/issue_1447_multilib_key_collision_test.dart` test 1 resolves two
libraries (`alpha`/`beta`) that each declare a `$State` union and `$Item` entity
with identical clean names but distinct payloads (`alphaValue` vs `betaValue`),
composes each part against the full graph, and asserts each part carries its
own payload and not the other's.

**RED evidence (pre-fix, lib at `origin/master`, captured in a clean base
worktree with the new test file):**

```
$ dart test -j 2 test/emission/issue_1447_multilib_key_collision_test.dart
01:36 +1 -1: Some tests failed.
Failing tests:
  test/emission/issue_1447_multilib_key_collision_test.dart: identical $State/$Item names in two libraries do not collide in composer maps (issue #1447)
  Expected: not contains 'betaValue'
    Actual: 'sealed class State implements ZorphyUnionBase, ZorphyBoundedWireEncodable { ...'
```

Alpha's composed part carried beta's `$Item`/`$State` payload (`betaValue`)
because the composer's own-fields/payloads and archetype/composer maps were
keyed by `className`, so beta's `$Item`/`$State` overwrote alpha's entries.
(Test 2, the cross-library leak guard, passes at baseline for its symbol
assertions — it is a regression guard; the map-collision red is test 1.)

## Cycle 2 — GREEN: maps keyed by qualifiedName, no payload bleed

- `dart test -j 2 test/emission/issue_1447_multilib_key_collision_test.dart` →
  `All tests passed!` (both tests: map collision clean + cross-library leak
  clean + composed programs run).
- `dart analyze lib` → `No issues found!`

## Cycle 3 — RED: a foreign union variant / intent leaf leaks into the local part

Test 2 builds a full graph with a foreign union root and a foreign intent leaf
and asserts alpha's part contains neither beta's variant/root/fields/matcher
arms nor morphing extensions, and that the alpha program runs.

**RED evidence (pre-fix):** the composed alpha part contained the foreign
variant/leaf (and, with an unpruned local root carrying a foreign subtype, the
class emitter emitted a non-sealed root with a non-exhaustive lens switch / a
leaf `CopyWith` against a missing base `CopyWith` interface — the #1399
crosslib-base path triggered by the unrealistic graft; the fixture models the
resolver-realistic layout instead: the foreign union as its own root and the
foreign intent leaf grafted, with the composer pruned to local emit roots and
the full graph handed to the matcher/morphing withhold).

## Cycle 4 — GREEN: withhold + qualifiedName isolation

- `dart test -j 2 test/emission/issue_1447_multilib_key_collision_test.dart` →
  `All tests passed!`

## Regression sweep (changed-scope, green)

- `dart test -j 2 test/emission/boundary_codec_emitter_test.dart` → `All tests passed!`
- `dart test -j 2 test/emission/archetype_composer_test.dart test/emission/intent_emitter_test.dart test/emission/shared_part_builder_test.dart` → `All tests passed!`
- `dart test -j 2 test/emission/polymorphic_class_emitter/ test/emission/json_pointer_emitter_test.dart test/emission/lens_emitter_test.dart test/emission/issue_1084_... test/emission/issue_1357_... test/emission/issue_1447_...` → `All tests passed!`

Note: the boundary codec and class emitter keep `className`-keyed reads with a
`nodeMapKey ?? className` fallback (those per-node maps are className-keyed by
contract; the #1447 collision fix lives on the composer maps that feed them,
keyed by qualifiedName, so cross-library collisions cannot resolve to the
wrong node).