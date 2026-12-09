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

## Cycle 2 — review round: the mirror is SIGNATURE ONLY

The automated review of #826 found three ways the mirror could state less than
the spec constructor it copies, all on the same seam: the decision is taken on
the parameter list alone, so everything else a `const` constructor can carry is
dropped.

1. **Asserts and initializer-list transforms.** `const $Money(this.cents) :
   assert(cents >= 0);` bijects onto the field list and generated
   `const Money(this.cents);` — `const Money(-5)` then compiles on the
   generated class while it is illegal on the spec's own. A transform
   (`const $Clamped({required this.id, required int seats}) : seats = seats < 0
   ? 0 : seats;`) is the same loss in the other direction: the mirror stores
   the raw argument instead of the transformed value.
2. **A default naming one of the class's OWN static members.**
   `static const fallback = 'x'; const $Example({this.id = fallback});` emits
   `this.id = fallback` into a class that does not re-declare the static, so the
   generated library does not compile. `$Example.fallback` /
   `Example.fallback` are the same reference in two spellings.
3. **A default's `$Child` model reference.** The field is emitted as
   `List<Child>`, but `const <$Child>[]` was spliced verbatim — a literal of an
   incompatible type against the field it initializes.

The contract chosen is one rule, applied in one place: the resolver carries the
parameter list only when the declaration is a bare signature, so a shape whose
contract cannot travel keeps today's `fromTrusted`-only surface instead of being
mirrored without it. The two coderabbit findings that asked for "skip or
document" get the skip, and the skip is documented on the field, on the
resolver and on the EMITTED constructor — the last one also closes the review's
"the no-mutable-list guarantee holds for `const` call sites only" note, because
the constructor is reachable in a plain call where it aliases the caller's
collection. The default-expression `$`-lowering reuses the token-aware
`_rewriteVariants` pass every other spliced fragment already gets, so a `$` in a
string literal or a comment is still copied verbatim.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_823_const_constructor_test.dart test/parser/polymorphic_ir_test.dart` → `01:06 +35 -10: Some tests failed.`
  Ten failures, each the review finding itself: the mirror is emitted for the
  assert, the transform and the own-static default; the `$Child` default is
  spliced unlowered; the emitted constructor carries no doc comment.

```
$ dart test -j 2 test/emission/issue_823_const_constructor_test.dart test/parser/polymorphic_ir_test.dart
  Expected: contains 'constParent({this.children=const<Child>[]});'
    Actual: '…constParent({this.children=const<$Child>[]});…'
01:06 +35 -10: Some tests failed.

Failing tests:
  test/emission/issue_823_const_constructor_test.dart: #823 a spec that does not declare one keeps today's output a const constructor carrying an assert is not mirrored
  test/emission/issue_823_const_constructor_test.dart: #823 a spec that does not declare one keeps today's output a const constructor with an initializer-list transform is not mirrored
  test/emission/issue_823_const_constructor_test.dart: #823 a spec that does not declare one keeps today's output a default naming one of the class own static members is not mirrored
  test/emission/issue_823_const_constructor_test.dart: #823 the spec const constructor is mirrored onto the concrete class a model type reference in a default lowers to the generated type
  test/parser/polymorphic_ir_test.dart: constConstructorParams (issue #823) an assert on the declaration is not carried
  … and 5 more
```

**GREEN evidence (all run in `zorphy/`):**

```
$ dart test -j 2 test/emission/issue_823_const_constructor_test.dart test/parser/polymorphic_ir_test.dart
01:07 +45: All tests passed!

$ dart analyze lib test/emission/issue_823_const_constructor_test.dart test/parser/polymorphic_ir_test.dart
No issues found!

$ dart test -j 2 test/parser/ test/emission/
04:31 +134: All tests passed!
```

`test/emission/` is the mirror tree of the emitter this cycle changes and
`test/parser/polymorphic_ir_test.dart` the pair of the IR file it touches. The
mutation sweep and the full suite belong to the merge gate, not to this round
(forklift#1184).

## Cycle 3 — review round 2: the mirror must not depend on what it cannot see

Three findings from the second review round, each pinned by one failing test
first:

1. `declaration_scanner`: `_secondDeclPattern` used `\w` for the neighbour
   name's first character, so `class A {} // class 3` read as a shared-line
   declaration and flagged the line unsafe to replace (a false merge
   conflict).
2. `hierarchy_resolver`: a redirecting const factory (`= $Count._`) counted
   as a bare signature — `= _Count` is not an initializer — so the mirror
   carried the parameters without the target's assert.
3. `hierarchy_resolver`: a default constructing another archetype
   (`const $Child(1)`) was mirrored even when `Child`'s own mirror was
   refused (its constructor carries an assert), splicing a call to a
   constructor the generated class does not have. Whether `Child` gets a
   mirror is decided per class, so a per-class resolver cannot prove it; such
   defaults are refused, while `$Child` in TYPE position
   (`const <$Child>[]`) still lowers and a non-archetype constructor
   (`const Duration(...)`) still travels.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/runtime/declaration_scanner_survivors_test.dart --name "a digit in trailing comment text"` → `00:00 +0 -1: Some tests failed.`
- `dart test -j 2 test/emission/issue_823_const_constructor_test.dart --name "redirecting const factory"` → `00:06 +0 -1: Some tests failed.`
- `dart test -j 2 test/emission/issue_823_const_constructor_test.dart --name "default constructing"` → `00:09 +1 -1: Some tests failed.`

```
Failing tests:
  test/runtime/declaration_scanner_survivors_test.dart: shared-line declarations (L114-L133, L320-L336) a digit in trailing comment text is not a declaration
  test/emission/issue_823_const_constructor_test.dart: #823 a spec that does not declare one keeps today's output a redirecting const factory is not mirrored
  test/emission/issue_823_const_constructor_test.dart: #823 a spec that does not declare one keeps today's output a default constructing another archetype is not mirrored
```

The fourth new test (`a default constructing a non-archetype is still
mirrored`) passes on the base — it pins the refusal's narrowness.

**GREEN evidence (all run in `zorphy/`):**

```
$ dart test -j 2 test/runtime/declaration_scanner_survivors_test.dart test/emission/issue_823_const_constructor_test.dart test/parser/polymorphic_ir_test.dart
02:12 +98: All tests passed!

$ dart analyze --fatal-infos lib/src/parser/hierarchy_resolver.dart lib/src/emission/polymorphic_class_emitter.dart lib/src/merge/declaration_scanner.dart test/emission/issue_823_const_constructor_test.dart test/runtime/declaration_scanner_survivors_test.dart
No issues found!

$ dart format --output=none --set-exit-if-changed <the same five files>
Formatted 5 files (0 changed)
```

Sliced to the findings-named suites; the full suite and the mutation sweep
belong to the merge gate (forklift#1184).
