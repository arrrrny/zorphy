# Tasks: zorphy 3.0.0 — as-built ledger

**Status**: reconciled with the shipped implementation (#309, #233, #226).
Reviewed source baseline: `7804c9aa78897ff34b6d3f4a9eb9cd5ea40e49ae`.

Legend:
- `[x]` shipped — the work landed; the link names where.
- `[~]` SUPERSEDED — an obsolete task from the pre-merge draft; kept only as
  decision history. Do NOT implement it. Never left unchecked.
- `[ ]` open — real residual work, linked to a live issue.

## Phase 1 — Colocated shared-part builder (SHIPPED)

- [x] T1. `zorphy/lib/src/shared_part_builder.dart` defines `zorphySharedPartBuilder`
  / `_ZorphySharedPartBuilder`, a plain `build_to: source` `build.Builder` that
  writes `buildStep.inputId.changeExtension('.zorphy.dart')` beside the input
  library. (#309)
- [x] T2. `zorphy/lib/builder.dart` `zorphyBuilder` returns `zorphySharedPartBuilder`. (#309)
- [x] T3. `zorphy/build.yaml` wires `build_extensions: { ".dart": [".zorphy.dart"] }`,
  `build_to: source`, `auto_apply: dependents`, `runs_before: [json_serializable]`. (#309)
- [x] T4. Same-package import closure resolved (`_samePackageClosure`); each library
  emits only the classes it declares, cross-library bases resolved into
  `superTypes`/`extends` (local-node emission). (#309, #278)
- [x] T5. Bounded resolution caches (retained IR graphs + parsed libraries, capped
  and cleared) so multi-library builds do not grow memory unbounded. (#309)
- [x] T6. `zorphy/test/parser/shared_part_builder_cache_test.dart` + cache tests prove one
  colocated `.zorphy.dart` per library, analyzer-clean, with the `// ignore_for_file`
  header preserved. (#309)
- [x] T7. CLI `create` template emits `part '<library>.zorphy.dart';`
  (`EntityTemplateGenerator.sharedPartUri`). (#309)

## Phase 2 — Zero-preset archetypes (SHIPPED)

- [x] T8. `zorphy_annotation/lib/src/archetypes.dart` defines the five zero-preset
  archetypes (`@ZorphyEntity`, `@ZorphyState`, `@ZorphyUnion`, `@ZorphyIntent`,
  `@ZorphyValue`); every preset and `generate*` toggle removed. (#233)
- [x] T9. v3 archetypes wired into the production `build_runner` pipeline. (#226)
- [x] T10. `zorphy/test/release/archetype_zero_toggle_gate_test.dart` pins the
  zero-toggle contract (no `generate*`, no optional Boolean, `replaySafe` required). (#233)

## Phase 3 — Superseded draft tasks (DO NOT IMPLEMENT)

- [~] S1. SUPERSEDED: emit a single `.zorphy.part` per library through
  build_runner's shared part. Rejected — build_runner forces that output under the
  reserved `_br_/` tree; #309 ships a colocated `.zorphy.dart` plain source output instead.
- [~] S2. SUPERSEDED: require the `enhanced-parts` experiment / `required_experiments`.
  Rejected — the colocated part needs no such experiment.
- [~] S3. SUPERSEDED: a lean/standard/full preset selector and a `zorphy_migrator lean`
  auto-migration command. Rejected — v3 dropped every preset and feature flag (#233);
  `zorphy_migrator`'s only command is `migrate` (the v2 -> v3 codemod, #249).
- [~] S4. SUPERSEDED: analyzer 13.x/14.x dual coverage. Rejected — CI pins analyzer 14
  only; the published constraint is `^14.0.0`.
- [~] S5. SUPERSEDED: delete `zorphy/lib/builder2.dart` (`zorphy2Builder`) as a 3.0.0
  task. Already removed; no `builder2.dart` remains.

## Phase 4 — Open residual work (live issues)

- [x] O1. Use `code_builder` for the remaining source emitters (the colocated builder
  is in place; some emitters still build source directly). arrrrny/zorphy#368
  — shipped: #368 is CLOSED; AGENTS.md §3.1 is the standing rule.
- [x] O2. Gate generated code across the supported Dart SDKs (not only the dev SDK).
  arrrrny/zorphy#365
  — shipped: #365 is CLOSED.
- [x] O3. Publish `3.0.0-dev.8` with merge hardening. arrrrny/zorphy#356
  — shipped: #356 is CLOSED; the line went on to `3.0.0` and is now `3.9.1`.
- [x] O4. Promote v3 to `3.0.0` final after hardened downstream verification
  (epic #270, release #254, epic #175).
  — shipped: `3.0.0` released 2026-11-30 (`CHANGELOG.md`); current line `3.9.1`.

## Verification

- `(cd zorphy && dart test test/parser/shared_part_builder_cache_test.dart)`
- `(cd zorphy/example && dart pub get && dart run build_runner build --delete-conflicting-outputs)`
- `(cd zorphy && dart analyze)`
- `(cd zorphy && dart test test/release/)` (release + documentation guards)
- `./scripts/local_ci.sh`