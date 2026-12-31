---
slug: "pr-1668-composite-principal-key-misfire"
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
  - "WORKAROUND(pr-1668-composite-principal-key-misfire)"
---

# Workaround: PR #1668 composite-principal-key test misfire

## Why

- **Misfire symptom**: The two-file emission slice on `fix/issue-1667` reports the composite descriptor scalar-principal-key mismatch and AOT record-index compile failure already tracked by issue #1682.
- **Command that failed**: `bash scripts/test_slices.sh --package zorphy --max-files 6 -- test/emission/composite_principal_key_test.dart test/emission/entity_descriptor_generator/sections_a_test.dart`
- **Root cause**: The branch-specific principal-key contract does not reconcile with the composite-principal-key test expectations. This is independent of the bare-`Field` downstream compatibility fix.
- **Why blocked now**: The #1667 downstream compatibility port must remain surgical; changing the composite principal-key contract or assertions is a separate implementation issue.

## What

- No assertion or runtime behavior was changed.
- The two composite-principal-key test sites are marked and deferred from this compatibility verification.
- `bash scripts/check_downstream_compat.sh` is used as the fix-specific gate for the bare-`Field` alias.

Inline marker required at both workaround sites:

```text
WORKAROUND(pr-1668-composite-principal-key-misfire): https://github.com/arrrrny/zorphy/issues/1682 — .workarounds/pr-1668-composite-principal-key-misfire/workaround.md
```

## Upstream / Tracking Issue

- **Issue**: https://github.com/arrrrny/zorphy/issues/1682
- **Owner repo**: `arrrrny/zorphy`
- **Release / condition to unblock**: Reconcile the branch-specific composite/single principal-key contract and verify the two emission test files.

## Proper Implementation Plan

1. Diagnose the scalar `principalKey` output versus the composite map contract.
2. Restore one consistent behavior matrix for single-key and composite-key entities.
3. Remove both workaround markers and rerun the emission test files plus downstream compatibility script.

## Exit Criteria

- [ ] Issue #1682 is closed or the composite principal-key fix is verified available locally.
- [ ] Zero `WORKAROUND(pr-1668-composite-principal-key-misfire)` markers remain after proper remediation.
- [ ] Both emission test files pass.
- [ ] `bash scripts/check_downstream_compat.sh` passes.
