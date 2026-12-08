# TDD Cycle Log — 823: const-constructible concrete archetypes

Scope: `zorphy/lib/src/parser/polymorphic_ir.dart` (one new IR field),
`zorphy/lib/src/parser/hierarchy_resolver.dart` (read it off the source),
`zorphy/lib/src/emission/polymorphic_class_emitter.dart` (emit it),
`zorphy/test/emission/issue_823_const_constructor_test.dart` (the contract).

A `@Zorphy*` spec that declares a `const` unnamed constructor generated a
concrete class with **no const constructor at all** — only `fromTrusted(...)`,
which drops `const` as soon as the class holds a collection field because it
snapshots it (`middleware = List<Type>.of(middleware)`). That makes the
archetype unusable in every const context; the one that bites is an
**annotation**, which Dart requires to be const-constructible. `zuraffa_core`
hand-writes `ZfaRoute` for exactly this reason.

`fromTrusted` is unchanged: it stays the boundary seam, taking every field and
snapshotting each collection. The spec's own `const` unnamed constructor is
mirrored beside it as a second constructor whose parameters are FIELD FORMALS
(`this.middleware`), so nothing is snapshotted and `const` survives — a const
list literal is immutable already, which is why a const context cannot hand
this constructor a mutable list by accident.

## Cycle 1 — RED: the spec's const constructor is not mirrored

`test/emission/issue_823_const_constructor_test.dart` encodes the contract: the
spec `const` unnamed constructor is mirrored (names, requiredness, defaults,
named AND positional formals); `fromTrusted` keeps its defensive snapshot; and
a spec that declares no const constructor — or one whose parameter list cannot
initialize the class (a field omitted, a parameter that names no field, a
`const` NAMED constructor, a non-const constructor, a fieldless class) — emits
exactly today's output. The last test is the issue's acceptance: a caller
builds the value in a `const` context and as an annotation, under
`dart analyze --fatal-infos`.

Run against the base (unfixed) emitter: the seven "keeps today's output" tests
pass, and the three that need the feature fail for the issue's exact reason —
the generated class has no unnamed const constructor.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_823_const_constructor_test.dart` → `00:14 +7 -3: Some tests failed.`
  Three failures, each the issue's own defect: the generated class has no
  unnamed const constructor. The seven opt-in assertions pass on the base,
  which is what makes this a behavior change and not snapshot churn.

```
$ dart test -j 2 test/emission/issue_823_const_constructor_test.dart
00:14 +7 -3: #823 the generated const constructor is usable where const is required a caller can build it in a const context and as an annotation [E]
  Expected: <0>
    Actual: <3>
  Analyzing lib...

    error - caller.dart:2:24 - Const variables must be initialized with a constant value. Try changing the initializer to be a constant expression. - const_initialized_with_non_constant_value
    error - caller.dart:2:24 - The class 'ZfaRoute' doesn't have an unnamed constant constructor. Try calling a different constructor. - const_with_undefined_constructor_default
    error - caller.dart:3:2 - The class 'ZfaRoute' doesn't have an unnamed constant constructor. Try calling a different constructor. - const_with_undefined_constructor_default

  3 issues found!

Failing tests:
  test/emission/issue_823_const_constructor_test.dart: #823 the generated const constructor is usable where const is required a caller can build it in a const context and as an annotation
  test/emission/issue_823_const_constructor_test.dart: #823 the spec const constructor is mirrored onto the concrete class named const constructor: names, requiredness and defaults
  test/emission/issue_823_const_constructor_test.dart: #823 the spec const constructor is mirrored onto the concrete class positional const constructor mirrors required and optional positionals
00:14 +7 -3: Some tests failed.
```

(`+7 -3`: the negative/no-opinion half of the contract passes on the base — the
change is opt-in by construction, so the RED is confined to the new behavior.)

## Cycle 2 — GREEN: one IR flag, one resolver read, one emitter branch

- `ZorphyNodeIr.constConstructorParams` — `List<ZorphyUserParamIr>?`, `null`
  when the source declares no const unnamed constructor, and carried through
  `copyWith` so the resolver's re-wiring cannot drop it.
- `HierarchyResolver._constConstructorParams` — walks
  `element.constructors`, takes the `isConst` one the analyzer names `new`
  (its unnamed marker), and maps its formal parameters with the same
  `ArchetypeParser.userParam` the user-member path uses (made public for this
  one reader; a field formal and a plain parameter are indistinguishable by
  `name`, which is why the emitter's coverage check — not a `this.` sniff —
  is what decides).
- `PolymorphicClassEmitter._specConstConstructor` — emits the mirrored
  constructor ahead of `fromTrusted`, but only when the parameter list can
  initialize the whole class: every parameter names a field and every field has
  a parameter. A partial list would leave an uninitialized `final`; a parameter
  that names no field has no storage. A fieldless class is skipped because
  `const X();` already exists there.

**GREEN evidence (all run in `zorphy/`):**

```
$ dart test -j 2 test/emission/issue_823_const_constructor_test.dart
00:16 +10: All tests passed!

$ dart analyze --fatal-infos lib/src/parser/ lib/src/emission/ test/emission/issue_823_const_constructor_test.dart
Analyzing parser, emission, issue_823_const_constructor_test.dart...
No issues found!

$ dart test -j 2 test/emission/ test/parser/
01:59 +146: All tests passed!

$ dart test -j 2 test/golden/ test/audit/
01:13 +172: All tests passed!

$ dart test -j 2 test/release/
00:54 +153: All tests passed!

$ dart test -j 2 test/contract_test/ test/archetypes/
00:20 +84: All tests passed!

$ dart test -j 2 test/generation/ test/runtime/
01:29 +1192: All tests passed!
```

`test/parser/polymorphic_ir_test.dart` — the 1:1 pair of the IR file this
change grows — gained four assertions: the parameter list (names,
requiredness, default) is carried on the node, a spec that declares none
carries `null`, a `const` NAMED constructor carries `null`, and `copyWith`
preserves the field (the resolver re-wires nodes through it, so a dropped flag
would silently disable the mirroring).

The generated surface for a spec that declares no const constructor is
byte-identical to the base — this is the opt-in guarantee the issue's
"cost / risk" section turns on — so no existing golden needed an edit.
