# TDD Cycle Log — 1018: default-valued constructors

Scope: `zorphy/lib/src/emission/polymorphic_class_emitter.dart` (carry the
declared default onto `fromTrusted`),
`zorphy/lib/src/emission/boundary_codec_emitter.dart` (apply it for an absent
wire key), `zorphy/lib/src/emission/archetype_composer.dart` (supply the vetted
default), `zorphy/lib/src/parser/bare_identifier.dart` (the shared
archetype-reference pattern),
`zorphy/test/emission/issue_1018_default_constructors_test.dart` (the
contract).

#823/#826 mirrored a spec's `const` unnamed constructor, defaults included.
Two seams still dropped a declared default:

- `fromTrusted` made every non-nullable field `required`, so
  `ClientConfig.fromTrusted()` could not be called with no arguments even
  though the spec declares defaults for every field (#607 had pinned that as
  "the all-supplied seam"; #1018 supersedes that decision).
- `fromWire` decoded every key unconditionally, recording a violation for an
  absent key, so a payload that omits a defaulted key was rejected instead of
  falling back to the declared value.

A default that names the spec's own static member, or that constructs another
archetype, is still refused: the generated class does not re-declare statics,
and whether another archetype got a mirrored constructor is a decision for
that class. Refused means the field keeps its pre-#1018 shape (required, or
nullable-optional), never a default that fails to compile.

## Cycle 1 — RED: the trusted seam and the wire decode drop the defaults

`test/emission/issue_1018_default_constructors_test.dart` encodes the
contract: defaults on `fromTrusted`, defaults at the `fromWire` argument
site, a violation kept for a present-but-corrupt key, refusals for
unresolvable defaults, and a probe that builds `ClientConfig()`,
`ClientConfig.fromTrusted()` and decodes `{}` under
`dart analyze --fatal-infos`. Run against the base (unfixed) emitters, five of
the eight tests fail for the issue's exact reasons.

**RED evidence (command run, output excerpted):**

- `dart test -j 2 test/emission/issue_1018_default_constructors_test.dart` → `02:08 +4 -5: Some tests failed.`

```bash
$ dart test -j 2 test/emission/issue_1018_default_constructors_test.dart
02:08 +4 -5: Some tests failed.

Failing tests:
  #1018 fromTrusted carries the declared defaults scalar and collection defaults land on the trusted seam
    Expected: contains 'ClientConfig.fromTrusted({this.timeout=constDuration(seconds:30),this.maxRedirects=5,Map<String,String>headers=const<String,String>{}})'
    Actual: '... ClientConfig.fromTrusted({requiredthis.timeout,requiredthis.maxRedirects,requiredMap<String,String>headers}) ...'
  #1018 fromWire falls back to the declared default an omitted key decodes to the declared default
    Expected: contains 'timeout:_timeout??constDuration(seconds:30)'
    Actual: '... ClientConfig.fromTrusted(timeout:_timeout!,maxRedirects:_maxRedirects!,headers:_headers!) ...'
  #1018 fromWire falls back to the declared default a present but corrupt key is still a violation
    Expected: contains 'if(raw_timeout!=null){'
  #1018 an unresolvable default is not carried a model type in a default lowers to the generated type
    Expected: contains 'Parent.fromTrusted({List<Child>children=const<Child>[]})'
    Actual: '... Parent.fromTrusted({requiredList<Child>children}):children=List<Child>.of(children); ...'
  #1018 the generated constructors are usable default constructors compile and run under --fatal-infos
    Expected: <0>
      Actual: <3>
    Analyzing lib...
      error - caller.dart:3:27 - The named parameter 'headers' is required, but there's no corresponding argument. - missing_required_argument
      error - caller.dart:3:27 - The named parameter 'maxRedirects' is required, but there's no corresponding argument. - missing_required_argument
      error - caller.dart:3:27 - The named parameter 'timeout' is required, but there's no corresponding argument. - missing_required_argument
    3 issues found!
```

The three passing tests are the coexistence of the #823 mirror and the
refusals that must not change, which is what makes this a behavior change and
not snapshot churn.

## Cycle 2 — GREEN: defaults carried and applied

- `_fromTrustedConstructor` carries each field's declared default (lowered and
  vetted by the shared `portableConstructorDefault`), so a defaulted field is
  optional and only the rest stay `required`. The collection initializer is
  untouched: a defaulted collection is still snapshotted.
- `BoundaryField.defaultValue` (supplied by the composer from the same helper)
  makes `fromWire` guard the decode on the raw value being present and pass
  `local ?? default` at the constructor call.
- The archetype-reference regex moved to `bare_identifier.dart`, one definition
  for the parser and the emitter.

**GREEN evidence (command run, output excerpted):**

```bash
$ dart test -j 1 test/emission/issue_1018_default_constructors_test.dart
02:14 +9: All tests passed!
```

The wire-capability matrix gained an omitted-key probe for every boundary kind
that can carry a default (`constructor defaults honor the matrix (#1018)`, 3
tests), and the two pins that asserted the old all-required seam (#607 and
#823) now assert the #1018 contract: the default rides on `fromTrusted`, and a
defaulted collection is still snapshotted.

## Cycle 3 — RED→GREEN: review findings on #1022

Scope: `boundary_codec_emitter.dart` (apply a default on KEY PRESENCE, not
decoded nullness; evaluate the default outside the decoder's parameter scope;
keep a nullable defaulted field's explicit null on the wire; still validate a
present null on a non-nullable defaulted field) and
`polymorphic_class_emitter.dart` (default-reference detection reads CODE
tokens only, so a `$Tier.` inside a string is prose, and a compound default is
scanned whole).

The contract gains four cases in
`zorphy/test/emission/issue_1018_default_constructors_test.dart` (present null
vs absent key at runtime, decoder-scope capture, string default kept,
compound own-static refused) and three direct cases in
`zorphy/test/emission/polymorphic_class_emitter_test.dart` for the shared
`portableConstructorDefault` helper.

**RED evidence (command run, output excerpted):**

```bash
$ dart test -j 2 test/emission/issue_1018_default_constructors_test.dart
00:30 +7 -7: Some tests failed.

Failing tests:
  ... an omitted key decodes to the declared default
  ... a present but corrupt key is still a violation
  ... an explicit null stays distinct from an absent key the fallback is keyed on presence, and a null round-trips
  ... an explicit null stays distinct from an absent key present null and absent key decode differently at runtime
  ... a decoder parameter cannot capture a library constant
  ... an archetype-looking default inside a string is kept
  ... a compound default naming an own static is refused
```

**GREEN evidence (command run, output excerpted):**

```bash
$ dart test -j 2 test/emission/issue_1018_default_constructors_test.dart
00:27 +14: All tests passed!
```

The related slice stayed green with the change:
`issue_607_union_leaf_constructor_defaults_test`, `issue_823_const_constructor_test`,
`boundary_codec_emitter_test`, `polymorphic_class_emitter_test`,
`bare_identifier_test` and `boundary_codec_golden_test` → `+113: All tests
passed!`; the wire-capability matrix (the boundary/patch/seed oracle) →
`+12: All tests passed!`.

The full suite is deferred to the merge gate (forklift#1184): this task
re-ran only the findings-named tests and their touched mirrors.
