# Spec 1109 — the promoted-batch survivors: TDD cycle log

Feature: kill the five unique undetected mutants the ratchet's sweep reported,
honestly — an assertion where one was missing, never an exclusion.

Each cycle below is one mutant. The protocol is the same for all five and is
stated once here: apply the exact mutation the report named to the source, run
the runtime descriptor suite (RED), restore the source from git (this PR ships
no `lib/**` change, so `git checkout --` discards only the mutant), and run the
same command again (GREEN). Commands run from `zorphy/`. **No whole-repo sweep
was run** — the runtime suite is ~43 s per mutant on a shared machine, and the
hand-applied pairs are the evidence the task asks for.

---

## Cycle 1 — `sections_b.dart:149`, `if (singleKey)` → `if (!(singleKey))`

Mutation: the guard around the emitted `principalKeyOf`. `return entity.id;`
is also produced by another emitted method, so every existing assertion stayed
true.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart   # mutant applied
00:00 +17 -1: EntityDescriptorGenerator principalKeyOf is emitted for a scalar identity only [E]
  Expected: contains 'Object principalKeyOf(Product entity)'
    Actual: '/// The reflection-free descriptor for [Product] (issue #251).\n'
     Which: does not contain 'Object principalKeyOf(Product entity)'
00:00 +19 -1: Some tests failed.
```

**GREEN:** the method's signature is pinned for a single key, and its absence
for a composite identity (where `.single` would throw during emission).

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart
00:00 +20: All tests passed!
```

---

## Cycle 2 — `statics.dart:15`, `[^A-Za-z0-9]+` → `[^A-Za-z0-9]-`

Mutation: the split class drops everything but a non-alphanumeric followed by a
literal `-`; `a+b-c` then keeps `-` inside a word. No runtime test reached
`_indexIdentifier` at all.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart   # mutant applied
00:00 +18 -1: EntityDescriptorGenerator an index name camel-cases on every non-alphanumeric run [E]
  Expected: contains 'static const ZorphyIndex<Listing> aBC ='
    Actual: '/// The declared indexes over [Listing] (issue #996).\n'
     Which: does not contain 'static const ZorphyIndex<Listing> aBC ='
00:00 +19 -1: Some tests failed.
```

**GREEN:** `a+b-c` camel-cases to `aBC`.

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart
00:00 +20: All tests passed!
```

---

## Cycle 3 — `statics.dart:15`, `[^A-Za-z0-9]+` → `[^A+Za-z0-9]+`

Mutation: `+` joins the negated class, so it stops being a separator.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart   # mutant applied
00:00 +18 -1: EntityDescriptorGenerator an index name camel-cases on every non-alphanumeric run [E]
  Expected: contains 'static const ZorphyIndex<Listing> aBC ='
    Actual: '/// The declared indexes over [Listing] (issue #996).\n'
     Which: does not contain 'static const ZorphyIndex<Listing> aBC ='
00:01 +19 -1: Some tests failed.
```

**GREEN:** same command after restore → `00:00 +20: All tests passed!`

---

## Cycle 4 — `statics.dart:15`, `[^A-Za-z0-9]+` → `[^A-Za+z0-9]+`

Mutation: `+` joins the negated class (and the `a+z` spelling narrows the
lowercase range), so `+` stops separating words.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart   # mutant applied
00:00 +18 -1: EntityDescriptorGenerator an index name camel-cases on every non-alphanumeric run [E]
  Expected: contains 'static const ZorphyIndex<Listing> aBC ='
    Actual: '/// The declared indexes over [Listing] (issue #996).\n'
     Which: does not contain 'static const ZorphyIndex<Listing> aBC ='
00:00 +19 -1: Some tests failed.
```

**GREEN:** same command after restore → `00:00 +20: All tests passed!`

---

## Cycle 5 — `statics.dart:15`, `[^A-Za-z0-9]+` → `[^A-Za-z0+9]+`

Mutation: `+` joins the negated class beside the digit range, so `+` stops
separating words.

**RED evidence (commands run):**

```
$ dart test -j 2 test/runtime/entity_descriptor_generator_test.dart   # mutant applied
00:00 +18 -1: EntityDescriptorGenerator an index name camel-cases on every non-alphanumeric run [E]
  Expected: contains 'static const ZorphyIndex<Listing> aBC ='
     Which: does not contain 'static const ZorphyIndex<Listing> aBC ='
00:01 +19 -1: Some tests failed.
```

**GREEN:** same command after restore → `00:00 +20: All tests passed!`

---

## Where the assertions live (and why there)

The mutation scope grades a file only through the commands its ladder
declares, and the first rung is `dart test --exclude-tags analyzer
test/runtime` plus its analyzer-tagged pass. The emission tests that already
touched these lines (`zorphy/test/emission/**`) are not on the ladder, so
assertions there would be true and grade nothing. Both pins therefore live in
`zorphy/test/runtime/entity_descriptor_generator_test.dart`, the runtime
descriptor suite the cheap rung already runs.
