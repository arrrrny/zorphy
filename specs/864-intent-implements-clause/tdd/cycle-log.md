# TDD Cycle Log — 864: ZorphyIntent keeps the declaration's `implements` clause

Issue: [arrrrny/zorphy#864](https://github.com/arrrrny/zorphy/issues/864)
Scope: `zorphy/lib/src/emitters/intent_emitter.dart`,
`zorphy/lib/src/parser/polymorphic_ir.dart`,
`zorphy/lib/src/parser/hierarchy_resolver.dart`.

No assessment artifact existed for this issue (`.specify/bugs/` is not present in
the repo), so the issue body is the plan.

## Cycle 1 — RED

Added `zorphy/test/emitters/intent_emitter_test.dart` (the mirrored test for
`intent_emitter.dart`): it resolves real analyzer elements, emits the intent
surface, and runs the emitted program so nominal conformance is proven, not
grepped.

```bash
cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart
```

**RED evidence:**

```text
00:06 +0 -1: #864 — declaration interfaces reach the generated intent the emitted class implements the declaration interface [E]
  Expected: contains 'implements ZorphyIntentBase, KernelContract'
    Actual: 'class LoadPriceIntent implements ZorphyIntentBase {\n'
00:15 +0 -4: Some tests failed.
```

`dart test -j 2 test/emitters/intent_emitter_test.dart` → `00:15 +0 -4: Some tests failed.`

The declaration promises `KernelContract`, the emitted class drops it, and the
runtime program cannot assign the generated intent to the interface.

## Cycle 2 — GREEN

Implemented:
- `ZorphyNodeIr.declaredInterfaces` carries the declaration's own non-archetype
  interfaces (source type text, `$`-prefix and generic arguments preserved);
- `HierarchyResolver._declaredInterfaces` reads `ClassElement.interfaces`,
  skipping interfaces whose element is itself an archetype declaration (those
  are the hierarchy `superTypes`, already lowered to generated names);
- `IntentEmitter._classSpec` folds them into the emitted parent set, deduped
  against `ZorphyIntentBase` and the hierarchy parents.

```bash
cd zorphy && dart format lib/src/emitters/intent_emitter.dart \
  lib/src/parser/polymorphic_ir.dart lib/src/parser/hierarchy_resolver.dart \
  test/emitters/intent_emitter_test.dart
cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart
```

```text
00:16 +4: All tests passed!
```

## No-regression slice

```bash
cd zorphy && dart test -j 2 \
  test/generation/polymorphic_intent_digest_test.dart \
  test/generation/intent_wire_boundary_test.dart \
  test/parser/polymorphic_ir_test.dart \
  test/runtime/hierarchy_resolver_evaluated_test.dart \
  test/runtime/polymorphic_ir_evaluated_test.dart \
  test/golden/archetype_composer_golden_test.dart
cd zorphy && dart analyze lib/src/emitters/intent_emitter.dart \
  lib/src/parser/polymorphic_ir.dart lib/src/parser/hierarchy_resolver.dart \
  test/emitters/intent_emitter_test.dart
```

```text
01:54 +116: All tests passed!
Analyzing ... No issues found!
```

The full suite is deferred to the merge gate (forklift#1184).

## Cycle 3 — PR review fixes

The automated review of #869 found three gaps in the Cycle 2 surface: import
prefixes were dropped by `getDisplayString()`, an interface naming the
declaration's own type parameter emitted an undefined `T`, and `copyWith` did
not expose the new field.

### RED

Prefixed import (`k.KernelContract`):

```bash
cd zorphy && dart test -j 1 test/emitters/intent_emitter_test.dart \
  --plain-name 'a prefixed interface keeps its import prefix'
```

**RED evidence:**

```text
Expected: contains 'implements ZorphyIntentBase, k.KernelContract'
  Actual: 'class LoadPriceIntent implements ZorphyIntentBase, KernelContract {\n'
00:06 +0 -1: Some tests failed.
```

`dart test -j 1 ... --plain-name 'a prefixed interface keeps its import prefix'` → `00:06 +0 -1: Some tests failed.`

Generic marker interface (`Marker<T>` on `$BoxIntent<T>`) with no class type
parameters emitted:

```bash
cd zorphy && dart test -j 1 test/emitters/intent_emitter_test.dart \
  --plain-name 'a generic marker interface naming the declaration type parameter compiles'
```

**RED evidence:**

```text
Expected: contains 'class BoxIntent<T> implements ZorphyIntentBase, Marker<T>'
  Actual: 'class BoxIntent implements ZorphyIntentBase, Marker<T> {\n'
00:06 +0 -1: Some tests failed.
```

`dart test -j 1 ... --plain-name 'a generic marker interface naming the declaration type parameter compiles'` → `00:06 +0 -1: Some tests failed.`

Member-bearing generic interface (`Holder<T> { T get value; }`) kept without a
conformance check:

```bash
cd zorphy && dart test -j 1 test/emitters/intent_emitter_test.dart \
  --plain-name 'an interface naming the declaration type parameter and declaring members is dropped with ZORPHY_E006'
```

**RED evidence:**

```text
Expected: contains ZorphyDiagnosticCode:<ZorphyDiagnosticCode.e006InterfaceTypeParameter>
  Actual: MappedListIterable<ZorphyDiagnostic, ZorphyDiagnosticCode>:[]
00:06 +0 -1: Some tests failed.
```

`dart test -j 1 ... --plain-name 'an interface naming the declaration type parameter and declaring members is dropped with ZORPHY_E006'` → `00:06 +0 -1: Some tests failed.`

### GREEN

Implemented:
- `_declaredInterfaces` pairs the declaration's `implements` clause source
  text (AST) with the resolved interface elements, so import prefixes and
  nested generic arguments keep the author's spelling; a library whose source
  cannot be read falls back to `getDisplayString()`.
- `IntentEmitter._classSpec` emits the node's type parameters
  (`PolymorphicClassEmitter.genericParameterSpec`, bounds included).
- A generic interface that names the declaration's own type parameters and
  declares members is dropped with the new `ZORPHY_E006`; a marker generic
  interface is kept (binding the parameter is all it needs).
- `ZorphyNodeIr.copyWith` exposes `declaredInterfaces`.

```bash
cd zorphy && dart test -j 2 test/emitters/intent_emitter_test.dart \
  test/parser/polymorphic_ir_test.dart test/runtime/polymorphic_ir_evaluated_test.dart
```

```text
00:53 +49: All tests passed!
```

No-regression slice:

```bash
cd zorphy && dart test -j 2 \
  test/generation/polymorphic_intent_digest_test.dart \
  test/generation/intent_wire_boundary_test.dart \
  test/runtime/hierarchy_resolver_evaluated_test.dart \
  test/golden/archetype_composer_golden_test.dart
```

```text
01:12 +81: All tests passed!
```

The full suite is deferred to the merge gate (forklift#1184).
