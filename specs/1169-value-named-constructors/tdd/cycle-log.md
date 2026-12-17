# TDD Cycle Log — 1169: named constructors mirrored onto generated value classes

Scope: `zorphy/lib/src/parser/polymorphic_ir/user_member_ir.dart` (the new
`ZorphyNamedConstructorIr`, and the field-formal/super-formal flags on
`ZorphyUserParamIr`), `zorphy/lib/src/parser/polymorphic_ir/node_ir.dart` (one
new IR list), `zorphy/lib/src/parser/archetype_parser.dart` (`userParam` reads
the two flags), `zorphy/lib/src/parser/hierarchy_resolver/node_reader.dart`
(read the named constructors off the element + AST), and
`zorphy/lib/src/emission/polymorphic_class_emitter/{class_constructors,class_spec_stage}.dart`
(mirror them).

A `@ZorphyValue` spec's NAMED constructors were silently dropped from the
generated class: only the primary constructor (and `fromTrusted`) reached the
`.zorphy.dart` part, so `$Config.mockFirst(...)` generated nothing and
`Config.mockFirst()` failed with `Undefined name`. The same spec syntax already
worked for unions, so the behavior differed by archetype.

The mirror reproduces a declaration EXACTLY or not at all: parameter list
(names, requiredness, defaults), the whole initializer list (asserts and
transforms included), documentation, and a redirect whose target the generated
class actually declares. A shape the generated class cannot carry (an
uninitialized field, a default naming a member that is not re-declared, a body
factory, a colliding name) is skipped, never emitted half-right.

## Cycle 1 — RED: named constructors are absent from the generated class

`test/emission/issue_1169_named_constructors_test.dart` encodes the contract:
the issue's own `$ZuraffaCommerceConfig` shape (a const unnamed constructor plus
`mockFirst` with an initializer list and `liveVendure` with a required field
formal), documentation, positional parameters, a plain parameter feeding an
initializer transform, an assert, a redirect to the mirrored unnamed
constructor and one to another named constructor, the refusal cases, the
value-archetype-only scope, and an end-to-end probe that analyzes and runs a
caller using both named constructors.

Run against the base (unfixed) emitter: the refusal/guard tests pass (they pin
what must NOT appear), and every test that needs the mirror fails for the
issue's exact reason.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_1169_named_constructors_test.dart`
  → `01:03 +7 -11: Some tests failed.`

```text
00:17 +0 -1: #1169 a value spec named constructor is mirrored a named const constructor with an initializer list is mirrored parameter for parameter [E]
  Expected: contains 'constZuraffaCommerceConfig.mockFirst({this.initialMarket=zfaDefaultMarket}):vendureEndpoint=null;'
    Actual: '... constZuraffaCommerceConfig({this.initialMarket=zfaDefaultMarket,this.vendureEndpoint});constZuraffaCommerceConfig.fromTrusted(...); ...'
     Which: does not contain 'constZuraffaCommerceConfig.mockFirst({this.initialMarket=zfaDefaultMarket}):vendureEndpoint=null;'
...
01:00 +7 -10: #1169 the mirrored constructors are usable a caller builds the value through both named constructors
01:03 +7 -11: #1169 the mirrored constructors are usable a caller builds the value through both named constructors [E]
01:03 +7 -11: Some tests failed.
```

(`+7 -11`: the negative half of the contract passes on the base, so the RED is
confined to the new behavior.)

## Cycle 2 — GREEN: one IR reader, one emitter path

- `ZorphyNamedConstructorIr` carries name, `isFactory`, `isConst`, parameters,
  initializer entries, redirect target and documentation;
  `ZorphyUserParamIr` gains `isFieldFormal` / `isSuperFormal`.
- `HierarchyResolver._namedConstructors` reads named constructors for a VALUE
  node only (a union keeps its own factory surface, #271), refusing:
  `fromTrusted`, super formals / `super(...)`, non-empty bodies, defaults or
  initializers that name the spec's own statics or another archetype's
  members.
- `PolymorphicClassEmitter._namedConstructors` mirrors the survivors last,
  after every other member, so the collision check sees the finished class; a
  generative constructor is carried only when its parameters and initializers
  initialize every field, and redirects are resolved to a fixpoint over the
  constructors the class actually declares.

**GREEN evidence:**

- `dart test -j 2 test/emission/issue_1169_named_constructors_test.dart`
  → `00:40 +19: All tests passed!`
- `dart test -j 2 test/parser/hierarchy_resolver/node_reader_test.dart`
  → `00:25 +16: All tests passed!`
- `dart test -j 2 test/emission/issue_823_const_constructor_test.dart test/emission/archetype_composer_test.dart test/emission/polymorphic_class_emitter_test.dart test/parser/polymorphic_ir_test.dart`
  → `02:14 +85: All tests passed!`
- `dart test -j 2 test/release/wire_capability_matrix_test.dart`
  → `00:26 +13: All tests passed!`
- `dart analyze --fatal-infos` on every touched source and test → `No issues found!`

The full suite is deferred to the merge gate; the slice above is the emission
and parser surface this change touches.
