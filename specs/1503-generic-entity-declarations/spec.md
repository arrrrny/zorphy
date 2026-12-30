# Spec: generic entity declarations (`class $Foo<T>`) in `zorphy create`/generator

Issue: arrrrny/zorphy#1503 (follow-up to #1456 criterion 2).

## Problem

`zorphy create` / `EntityConfig` / `EntityTemplateGenerator` have no generics
surface: `EntityConfig` carries no type-parameter list, the create command
exposes no generics flag, and the template generator emits no type parameters.
A caller cannot scaffold a generic archetype such as `class $Box<T>`.

## Requirement (the issue body — the whole contract)

1. `EntityConfig`/field model: a type-parameter list on the entity (and how
   variant/subtype generics compose).
2. `EntityTemplateGenerator`: emit `<T...>` on the `$` archetype and the
   generated members, keeping default scaffolds byte-identical when absent.
3. CLI: a `--type-param`/generics flag, and tests that the generated generic
   declaration parses and the default output stays unchanged.

## Design

- `EntityConfig` gains `List<String> typeParams` (default `const []`) and
  `copyWith` carries it. Empty = the historical non-generic form.
- `EntityTemplateGenerator` emits the type parameters on the root `$` class
  (`class $Box<T>`) via code_builder `Class.types` (no `StringBuffer` in the
  emission path, per the zorphy constitution). Composition: a union variant or
  subtype of a generic root declares the root's type parameters and implements
  the root with type arguments (`class $Circle<T> implements $Shape<T>`);
  an inline subtype of a generic sealed root does the same. Non-generic roots
  are emitted exactly as before.
- `CreateCommand` gains a repeatable `--type-param <name>` (validated as a
  Dart identifier, not a reserved word, deduplicated) that feeds
  `EntityConfig.typeParams`.

## Acceptance

The issue body carries no formal `- [ ]` checklist (see §2b of the implement
brief), so the definition of done is the three requirement bullets above plus
the brief's GOAL criteria: the named tests fail-then-pass, `dart analyze` is
clean, and the default output is byte-identical.

## Out of scope

The build_runner shared-part emitter (`shared_part_builder.dart`, the concrete
`<Library>.zorphy.dart` descriptor side) is not named by the issue and is not
changed here; the scaffold library the CLI emits is. A generic scaffold's
shared part is a separate follow-up.