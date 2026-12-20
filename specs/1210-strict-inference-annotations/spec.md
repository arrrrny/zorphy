# Spec 1210 — strict-inference-safe annotation constructors

Issue: arrrrny/zorphy#1210 (bug).

## Problem

`ZorphyField<T, V>` and `ZorphyIndex<T>` double as class/field annotations
(`@ZorphyField(wireName: …)`, `@ZorphyIndex([#sellerId, #sku])`) and as the
generic runtime descriptors the generator emits. The annotation form passes no
type arguments, and an unconstrained type parameter makes that inference fall
back to `dynamic`, which a consumer with

```yaml
analyzer:
  language:
    strict-inference: true
```

reports as `inference_failure_on_instance_creation` at every annotation site
(measured: 214 sites in `arrrrny/dart_web_scraper`). Users cannot reasonably
write `@ZorphyIndex<…>`: the type parameter is an implementation detail of the
annotation.

## Fix

Declare the type parameters with an explicit `Object?` bound. The bound is the
same type set as no bound (every type is a subtype of `Object?`, including
`dynamic`, `void` and `Null`), but a *declared* bound changes instantiate-to-
bound from `dynamic` to that bound, so the analyzer has no failed inference to
report. Both classes live in `zorphy_annotation/lib/src/zorphy_field.dart`.

Measured behavior (Dart 3.14.0, `zorphy_annotation`'s own strict-inference
`analysis_options.yaml`):

- `class A<T>` + `@A()` → `inference_failure_on_instance_creation`
- `class G<T extends Object?>` + `@G()` → clean; `const G().runtimeType` is
  `G<Object?>`, not `G<dynamic>`
- with several parameters, every unconstrained one still warns, so both
  parameters of `ZorphyField<T, V>` carry the bound.

## Acceptance

The issue body carries no acceptance checklist (`acceptance checklist: none on
the issue`). Done means: bare annotation forms analyze clean under
strict-inference, the existing runtime contract is unchanged, and the
regression tests fail before the change and pass after it.

## Out of scope (named)

- Splitting the annotation from the runtime descriptor into two classes: a
  breaking public-API change (generated code and every `ZorphyField<T, V>` /
  `ZorphyIndex<T>` consumer reference the generic type), not the minimal fix the
  bug asks for.
- The pre-existing `curly_braces_in_flow_control_structures` info in
  `zorphy_annotation/lib/src/list_patch_delta.dart` (untouched by this change).
