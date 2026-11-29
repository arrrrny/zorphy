# Chore Assessment: Code-builder CLI emission

- **Slug**: code-builder-cli-emission
- **Created**: 2026-11-29
- **Source**: https://github.com/arrrrny/zorphy/issues/382
- **Verdict**: in scope
- **Size**: small

## Report (verbatim or summarized)

Issue #382 asks Zorphy to enforce its zero-`StringBuffer` codegen constitution in the CLI layer. It identifies three `StringBuffer` uses in `entity_creator.dart`, display formatting in CLI result models, parsing helpers in `naming_utils.dart`, and smart-merge source-text assembly in `lib/src/merge/`.

## Summary

This is a bounded maintenance migration: Dart source emission in the CLI must use `package:code_builder`, while non-emission string handling must be explicitly distinguished from code generation. No user-facing behavior changes are intended.

## Constitution Check

`AGENTS.md` §3.1 requires 100% `package:code_builder` emission. The implementation will preserve that rule for every path that constructs Dart declarations, directives, or generated source. The constitution will be clarified narrowly to permit `StringBuffer` only for terminal/display formatting, parsing, and smart-merge manipulation of existing source text; those exceptions do not permit constructing new Dart declarations.

## Affected Paths

- `zorphy/lib/src/cli/entity_creator.dart` — enum emission, enum barrel emission, and generated field insertion currently assemble Dart source with `StringBuffer`.
- `zorphy/lib/src/cli/models/doctor_result.dart` — terminal display formatting; not emission.
- `zorphy/lib/src/cli/models/validation_result.dart` — terminal display formatting; not emission.
- `zorphy/lib/src/cli/models/update_result.dart` — terminal display formatting; not emission.
- `zorphy/lib/src/cli/utils/naming_utils.dart` — generic type-string tokenization; not emission.
- `zorphy/lib/src/ast/type_ref.dart` — generic type-string tokenization for code_builder references; not emission.
- `zorphy/lib/src/merge/ast_diff.dart` — comparison of existing source spans; not emission.
- `zorphy/lib/src/merge/merge_strategy.dart` — region-level manipulation of existing and already-generated source; not emission.
- `zorphy/lib/src/merge/merge_orchestrator.dart` — structural source-text merge and diff formatting; not emission.
- `AGENTS.md` — clarify the emission boundary without weakening the codegen rule.
- `zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart` — extend the structural gate to `entity_creator.dart`.
- `zorphy/test/enum_keyword_escape_test.dart` and focused CLI tests — preserve enum, barrel, and field-insertion behavior.

## Proposed Approach

**Preferred**: Build enum declarations, enum barrel directives, and inserted field declarations as code_builder specs, emit them with `DartEmitter`, and format complete generated libraries with `DartFormatter`. Keep merge/display/parsing implementations unchanged and document their non-emission scope in the constitution.

**Alternatives**:
- Migrate smart-merge buffers to code_builder as well. Rejected for this issue: merge operates on arbitrary existing source regions and preserves user text verbatim, so AST re-emission would broaden scope and risk behavior changes.

**Paths likely to change**:
- `AGENTS.md`
- `.specify/chores/code-builder-cli-emission/assessment.md`
- `zorphy/lib/src/cli/entity_creator.dart`
- `zorphy/test/audit/source_emitter_stringbuffer_audit_test.dart`
- focused CLI emission tests

**Verification to run**:
- Focused enum/entity CLI tests with `dart test -j 2`.
- Source-emitter `StringBuffer` audit.
- `dart format` and `dart analyze` on touched paths.

## Risks & Considerations

- Enum and barrel formatting must remain stable, including explicit `member:wire` values and keyword escaping.
- Field insertion must preserve existing source bytes outside the inserted declarations and continue escaping JSON names.
- Timestamp headers remain intentionally wall-clock-dependent.

## Open Questions

None.
