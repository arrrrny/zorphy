# TDD cycle-log — code-emission-ast-migration (#1580)

Chore: migrate raw `Code(...)` string templates in `zorphy/lib/src/emission/**`
to typed `code_builder` AST, and ratchet the count in CI. Issue #1580.

## RED → GREEN 1: emit_stage.dart return bodies (commit 76f1d470)

**RED evidence** — `dart test test/emission/raw_code_ratchet_test.dart` with the
pre-conversion `emit_stage.dart` checked out (commit 76f1d470~1):
```
00:00 +0 -1: raw Code( ratchet (#1580) emit_stage.dart non-defaultTo templates are typed (0 raw Code()) [E]
  Expected: <0>
    Actual: <2>
  emit_stage.dart return bodies must build via typed code_builder AST ... Found 2 non-defaultTo raw Code(.
00:00 +0 -2: Some tests failed.
```
(GREEN — 76f1d470: restored converted `emit_stage.dart`, same command →
`00:00 +2: All tests passed!`.) No output drift: `emit_stage_test.dart` and
`boundary_codec_golden_test.dart` green.

## RED → GREEN 2: entity_descriptor_generator sections_a/sections_b (this PR)

The descriptor emitters build method bodies as raw `Code('return <expr>;')`.
Converting the single-return bodies to typed nodes (`literalString`/`literalNum`/
`literalNull`/`literalMap`/`.call`/`.property`/`.operatorAdd`/`.returned.statement`)
reduces the tree count; the ratchet baseline is tightened to the measured count
in the same change.

- **RED evidence** — baseline tightened to 276 with the ORIGINAL
  (unconverted) sections; `dart test test/emission/raw_code_ratchet_test.dart`:
  ```
  00:00 +1 -1: raw Code( ratchet (#1580) emission tree raw Code( count is ratcheted (<= baseline) [E]
    Expected: a value less than or equal to <276>
      Actual: <291>
    raw Code( in lib/src/emission/** is 291, above the ratcheted baseline 276. ...
  00:00 +1 -1: Some tests failed.
  ```
  Summary: → +1 -1: Some tests failed. (Test B red: Expected <=276, Actual 291.)
- **GREEN** — with `sections_a.dart`/`sections_b.dart` converted to typed nodes,
  same command → `00:00 +2: All tests passed!`. Count 291 → 276
  (sections_a 14 → 5, sections_b 11 → 5).
- Zero-drift proof: the converted emitters produce byte-identical generated
  output — `dart test test/emission/entity_descriptor_generator_test.dart
  test/emission/entity_descriptor_test.dart test/emission/entity_descriptor_generator/`
  → `All tests passed!` (71 tests), and `dart analyze` on the two files clean.

## GREEN → 3: boundary_codec_emitter towire_body/fromwire_body (priority files)

Converted the cleanly-convertible single-returns/declarations in the brief's
priority directory to typed nodes, leaving the if/assign/interpolate/typed-decl
residuals named:

- `towire_body.dart` 9 → 5: the two `final map = <String, Object?>{…}` map
  declarations via `declareFinal(...).assign(literalMap(...)).statement`,
  `final <local> = this.<field>` via `declareFinal(...).assign(refer('this')
  .property(...))`, and `return map;` via `refer('map').returned.statement`.
  Residual: the recursion-guard `if`/`throw`, the `map[k] = v` assignments
  (no Assign node), and the interpolated `$runtimeType` value (no Interpolate
  node).
- `fromwire_body.dart` 28 → 26: `final violations = <FieldViolation>[];` via
  `declareFinal(...).assign(literalList(...)).statement` and
  `final value = this;` via `declareFinal(...).assign(refer('this')).statement`.
  Residual: the schemaVersion/depth/intent-tag `if` blocks, the `rawMap = …`
  assignments (no Assign node), the `var rawMap` declaration (declareFinal is
  final-only), and the dispatch `return …fold(closures)` chains.

Zero-drift proof (both files): `dart test test/golden/boundary_codec_golden_test.dart
test/emission/boundary_codec_emitter/` → `All tests passed!` (83 tests), and
`dart analyze` clean on both. Cumulative tree count 291 → 270
(ratchet baseline 276 → 270 in this change; RED 291 > 276 captured before the
sections conversion, GREEN 276 ≤ 276 after).

## RED → GREEN 3: polymorphic_patch_emitter/member_stage_{apply,envelope} + intent_emitter _zorphyIntentIdentical (da52fdc)

- **RED evidence** (pre-migration tree dfa255ff, the parent of da52fdc): the
  three clean single-expression bodies were still raw `Code(` templates, so the
  global ratchet counted them. Command (from `zorphy/`):
  `dart test test/emission/raw_code_ratchet_test.dart` → `00:00 +1 -1: Some tests failed.` (Test B: Expected ≤ 270, Actual 273).
  Authentic output:
  ```
  00:00 +1 -1: raw Code( ratchet (#1580) emission tree raw Code( count is ratcheted (<= baseline) [E]
    Expected: a value less than or equal to <270>
      Actual: <273>
       Which: is not a value less than or equal to <270>
    raw Code( in lib/src/emission/** is 273, above the ratcheted baseline 270. Migrate the new templates
    to typed code_builder AST (#1580) — do not add raw Code( templates.
  00:00 +1 -1: Some tests failed.
  ```
  Test B red (273 > baseline 270); Test A green.
- GREEN (da52fdc): the three bodies converted to typed code_builder nodes —
  `member_stage_envelope.dart` empty-field invert (`return this;`) and toWire
  (`return target;`), `member_stage_apply.dart` empty-field apply
  (`return target;`), and `intent_emitter.dart` `_zorphyIntentIdentical`
  (`return identical(a, b);` → `Block.of([refer('identical').call([
  refer('a'), refer('b')]).returned.statement]`) — mirroring the 5f0b3a8b
  precedent (`refer(...).returned.statement` in a `Block`). Command:
  `dart test test/emission/raw_code_ratchet_test.dart` → `00:00 +2: All tests
  passed!`
  Count 273 → 270 (baseline 270 ≤ 270, unchanged). Zero-drift: the converted
  methods emit byte-identical output — `dart test
  test/emission/polymorphic_patch_emitter/` (37), `dart test
  test/emission/intent_emitter/` (24), `dart test
  test/emitters/intent_emitter_test.dart` (10) → `All tests passed!`, and
  `dart format` clean on the touched files (a follow-up commit reformatted
  intent_emitter.dart and decode_test.dart; whitespace-only, no semantic
  change).

## Named residuals (code_builder 4.13 API gaps — reported, not hidden)

The remaining raw `Code(` in these files are constructs for which code_builder
4.13.0 exposes no node (verified by reading `~/.pub-cache/.../code_builder-4.13.0`):

- no `If`/`Assign`/bare-`return`/switch-statement/`InterpolatedString` node,
  and `declareFinal` is untyped (no explicit type in output);
- `Parameter.defaultTo` is `Code?`;
- `Field.defaultValue` is an opaque `String`.

Residuals in sections_a/sections_b: a list built from the `fieldDescriptor`
String-seam, a helper-returned body (`_validateKeyBody`), the constant
`_keySegmentBody`, a single-key arm guarded by `if`/`throw` (no if/throw nodes),
and a `switch` statement (no switch-statement node; the switch *expression* is
expression-position only). These are statements/String-seams, not typed
expressions, and are carried as named residuals rather than hidden.

## Ratchet

`test/emission/raw_code_ratchet_test.dart` Test B ceiling lowered 293 → 276 in
the same change that reduced the count (never to silence a failure without the
migration). Any PR adding a raw `Code(` above the ceiling fails CI.
## RED → GREEN 4: mock_fixture_emitter + polymorphic_patch_emitter single-returns (this fix)

Converted three cleanly-convertible single-return bodies to typed
`refer(...).returned.statement`, following the #1580 idiom (precedent
5f0b3a8b), to bring the tree back to the ratcheted ceiling after it had
drifted to 273:

- `mock_fixture_emitter/collection_seeds.dart` — `return patch;` →
  `refer('patch').returned.statement`
- `mock_fixture_emitter/fixture_helpers.dart` — `return maps;` →
  `refer('maps').returned.statement`
- `polymorphic_patch_emitter/member_stage_apply.dart` — `return target;` →
  `refer('target').returned.statement`

- **RED evidence** — `dart test test/emission/raw_code_ratchet_test.dart` with
  the three conversions stashed (pre-fix tree):
  → pre-fix the suite was red: Some tests failed (raw Code( ratchet expected ≤ 270, actual 273).
  ```
  00:00 +1 -1: raw Code( ratchet (#1580) emission tree raw Code( count is ratcheted (<= baseline) [E]
    Expected: a value less than or equal to <270>
      Actual: <273>
  → 00:00 +1 -1: Some tests failed.
  ```
  (Same failure as CI run 53052174872, `test` job.)
- **GREEN** — with the conversions applied, same command →
  `00:00 +2: All tests passed!` (count 273 → 270; ceiling unchanged at 270).
- Zero-drift by construction: each replacement is the #1580 idiom
  `Expression.statement` (`ToCodeExpression(this, true)`, code_builder 4.13),
  which emits byte-identical `return <expr>;` to the replaced
  `const Code('return <expr>;')`. Per the surgical fix brief, verification was
  scoped to the failing test file (the ratchet, RED→GREEN above); the golden
  suites were not re-run per that scope. The three edits are single-line,
  output-identical one-liners on the already-verified #1580 idiom.
