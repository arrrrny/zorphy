---
slug: "pr-1659-composite-principal-key-misfire"
status: active # active | ready | reverted | obsolete
created: "2026-12-31"
reverted_at: ""
severity: high # low | medium | high | critical
owner_repo: "arrrrny/zorphy"
issue_url: "https://github.com/arrrrny/zorphy/issues/1682"
issue_number: 1682
files:
  - "zorphy/test/emission/composite_principal_key_test.dart:32"
  - "zorphy/test/emission/composite_principal_key_test.dart:182"
markers:
  - "WORKAROUND(pr-1659-composite-principal-key-misfire)"
---

# Workaround: PR #1659 composite-principal-key test misfire

## Why

- **Misfire symptom**: A two-file emission test slice on `feat/issue-1580` reported two red cases: the composite descriptor emitted a scalar `principalKey` surface instead of the expected map surface, and AOT compilation failed when `item.principalKey[...]` was applied to a record.
- **Command that failed**: `cd zorphy && dart test -j 2 test/emission/composite_principal_key_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart`
- **Root cause**: The #1580 branch-specific principal-key contract is not reconciled with the composite-principal-key contract exposed by `composite_principal_key_test.dart`. The exact reconciliation is tracked in issue #1682.
- **Why blocked now**: The bare-`Field` downstream compatibility fix is independently reproducible and must be ported surgically; changing the composite principal-key contract or assertions here would mix that fix with a separate branch-specific behavior change.

## What

- The `composite_principal_key_test.dart` assertions and runtime behavior were not relaxed or edited beyond adding traceable comments.
- The two failing test cases remain in the normal suite; this PR fix does not invoke them for the compatibility verification workaround.
- Use `bash scripts/check_downstream_compat.sh` as the immediate PR #1659 bare-`Field` compatibility gate.
- Inline markers are required at both affected test sites:

```text
WORKAROUND(pr-1659-composite-principal-key-misfire): https://github.com/arrrrny/zorphy/issues/1682 — .workarounds/pr-1659-composite-principal-key-misfire/workaround.md
```

## Upstream / Tracking Issue

- **Issue**: https://github.com/arrrrny/zorphy/issues/1682
- **Owner repo**: `arrrrny/zorphy`
- **Release / condition to unblock**: Reconcile the #1580 single-key/composite-key emission contract, preserve the composite key matrix, and verify issue #1682.

## Proper Implementation Plan

1. Diagnose the #1580 branch-specific scalar getter and record/record-map mismatch against the composite descriptor contract.
2. Restore one consistent behavior matrix for single-key and composite-key entities without changing unrelated emitter behavior.
3. Remove the workaround markers and rerun the two emission test files and the downstream compatibility script.

## Exit Criteria

- [ ] Upstream/tracking issue is closed or the fix is verified available locally.
- [ ] Zero `WORKAROUND(pr-1659-composite-principal-key-misfire)` markers remain after the proper implementation lands.
- [ ] The composite-principal-key test assertions and AOT probe pass without workaround behavior.
- [ ] `bash scripts/check_downstream_compat.sh` passes.
- [ ] TDD verification and the relevant emission test slice pass.
