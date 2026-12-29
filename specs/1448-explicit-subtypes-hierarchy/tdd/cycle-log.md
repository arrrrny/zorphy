# TDD cycle log — issue #1448: wire `explicitSubTypes` + fix cross-package / diamond / mixed inheritance

Feature: `[parser] Wire ZorphyEntity.explicitSubTypes and fix cross-package and multiple/diamond inheritance`
Branch: `fix/issue-1448`
Scope: `zorphy/lib/src/parser/hierarchy_resolver.dart` (+ `resolver_graph_checks.dart`, `resolve_phases.dart`, `resolve_finalize.dart` for the `_Declaration.declaration` plumbing)
Pairs: `zorphy/test/parser/hierarchy_resolver_test.dart` (extended, existing #969/#996/#1013/#1035/#1272/#1273 groups preserved), `zorphy/test/parser/hierarchy_resolver/resolver_graph_checks_test.dart` (extended)

Red-first evidence per behavior. Each `**RED evidence**` block is the exact failing
command + output on the unfixed tree; the matching green is the same test after the fix.

## 1. explicitSubTypes wires the child and un-leaves the parent

**RED evidence (before the fix — `explicitSubTypes` was parsed into the model but never read by `HierarchyResolver`, so the parent stayed a leaf and the child stayed a separate root):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver_test.dart -n "wires the child"
00:09 +0 -1: a parent's explicitSubTypes wires the child and un-leaves the parent [E]
  Expected: false
  Actual:   true
  a parent with a declared subtype is not a concrete leaf
→ +0 -1
Some tests failed.
```

GREEN after (same file, all groups incl. the preserved #969/#996/#1013/#1035/#1272/#1273):

```
$ dart test -j 2 test/parser/hierarchy_resolver_test.dart
00:41 +21: All tests passed!
```

## 2. explicitSubTypes agreeing with an `implements` edge is idempotent (no false E002)

Regression guard — green before and after (registering the same edge twice must not
be reported as a refusal). RED n/a (guard); GREEN after:

```
$ dart test -j 2 test/parser/hierarchy_resolver_test.dart -n "idempotent"
00:35 +18: explicitSubTypes agreeing with an implements edge is idempotent
00:41 +21: All tests passed!
```

## 3. explicitSubTypes naming a non-archetype is refused, not dropped

**RED evidence (before: the entry was ignored, no diagnostic):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver_test.dart -n "non-archetype"
00:15 -3: explicitSubTypes naming a non-archetype is refused, not dropped [E]
  Expected: true
  Actual:   false
  an explicitSubTypes entry that is not an archetype in the resolved hierarchy must
  be refused, not silently dropped
→ +0 -1
Some tests failed.
```

GREEN after: passes (E002 naming `NotAnArchetype`).

## 4. Cross-package archetype parent outside the graph is refused, not dropped

**RED evidence (before: the foreign parent was dropped silently — the child emitted standalone, zero diagnostics):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver_test.dart -n "foreign archetype parent"
00:17 -4: a foreign archetype parent outside the graph is refused, not dropped [E]
  Expected: true
  Actual:   false
  a foreign archetype parent outside the graph must be refused with a clear
  diagnostic, not dropped silently
→ +0 -1
Some tests failed.
```

GREEN after (fixture per the #1262 harness: foreign `money` package with `$Parent`,
`wallet.dart` at the root implementing it, resolved alone):

```
00:15 +3: a foreign archetype parent outside the graph is refused, not dropped
00:17 +4: All tests passed!
```

## 5. Diamond of archetype parents is refused with E002 (resolver_graph_checks_test.dart)

**RED evidence (before: the second parent was dropped silently, no diagnostic):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolver_graph_checks_test.dart -n "diamond"
00:17 -1: a diamond of archetype parents is refused with E002 [E]
  a diamond has two disjoint archetype parents ($A, $B); the second must not be
  silently dropped
→ +0 -1
Some tests failed.
```

GREEN after: passes.

## 6. Mixed archetypes (entity + value) are refused with E002

**RED evidence (before: silently narrowed to the nearest archetype, no diagnostic):**

```
$ cd zorphy && dart test -j 2 test/parser/hierarchy_resolver/resolver_graph_checks_test.dart -n "mixed archetypes"
00:21 -2: mixed archetypes (entity + value) are refused with E002 [E]
  an entity implementing a disjoint value archetype mixes archetypes and must be
  refused, not silently narrowed
→ +0 -1
Some tests failed.
```

GREEN after: passes.

## 7. Single chain (`extends $Mid implements $Root`, `$Mid extends $Root`) stays clean

Regression guard — green before and after (the new branching detection must not
false-positive on a same-chain ancestor):

```
00:17 +3: a single chain (extends Mid implements Root) is not a diamond
00:18 +6: All tests passed!
```

## Not run here

Full suite deferred to the merge gate (`scripts/local_ci.sh`); this PR runs the touched
slices: `test/parser/hierarchy_resolver_test.dart`,
`test/parser/hierarchy_resolver/resolver_graph_checks_test.dart`, `test/parser/**`
(276 passed), `test/archetypes/**` (55 passed), and the #1262 foreign-package test
(2 passed).