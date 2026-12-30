# TDD cycle-log — code-emission-ast-migration (#1580)

Chore: migrate raw `Code(...)` string templates in `zorphy/lib/src/emission/**`
to typed `code_builder` AST, and ratchet the count in CI. Issue #1580.

## RED → GREEN 1: emit_stage.dart return bodies (prior commit 76f1d470)

- RED (committed in f93cb137, the test-first commit): the new
  `test/emission/raw_code_ratchet_test.dart` Test A failed on the committed
  `emit_stage.dart`, which had 2 non-`defaultTo` raw `Code(` return-body
  templates. Command:
  `dart test test/emission/raw_code_ratchet_test.dart` → Test A red.
- GREEN (76f1d470): `emit_stage.dart` return bodies rebuilt as typed
  `code_builder` nodes (`Method`/`Block`/`refer(...).call(...).returned.statement`,
  `declareFinal`); Test A green (0 non-`defaultTo` raw `Code(`). No output
  drift: `test/emission/boundary_codec_emitter/emit_stage_test.dart` and
  `test/golden/boundary_codec_golden_test.dart` green.

## RED → GREEN 2: entity_descriptor_generator sections_a/sections_b (this PR)

The descriptor emitters build method bodies as raw `Code('return <expr>;')`.
Converting the single-return bodies to typed nodes (`literalString`/`literalNum`/
`literalNull`/`literalMap`/`.call`/`.property`/`.operatorAdd`/`.returned.statement`)
reduces the tree count; the ratchet baseline is tightened to the measured count
in the same change.

- RED — baseline tightened to 276 with the ORIGINAL (unconverted) sections:
  command `dart test test/emission/raw_code_ratchet_test.dart` →
  ```
  Expected: a value less than or equal to <276>
    Actual: <291>
  raw Code( in lib/src/emission/** is 291, above the ratcheted baseline 276.
  ```
  (Test B fails; Test A green.)
- GREEN — with `sections_a.dart`/`sections_b.dart` converted to typed nodes:
  command `dart test test/emission/raw_code_ratchet_test.dart` →
  ```
  00:00 +2: All tests passed!
  ```
  Count 291 → 276 (sections_a 14 → 5, sections_b 11 → 5).
- Zero-drift proof: the converted emitters produce byte-identical generated
  output — `dart test test/emission/entity_descriptor_generator_test.dart
  test/emission/entity_descriptor_test.dart test/emission/entity_descriptor_generator/`
  → `All tests passed!` (71 tests), and `dart analyze` on the two files clean.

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