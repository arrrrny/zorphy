# Guard CLI Contract: check_kill_set_non_regression.sh

## Invocation
```bash
bash scripts/check_kill_set_non_regression.sh \
  --base <git-ref> --head <git-ref> \
  --base-report <xunit-path> --head-report <xunit-path> \
  [--scope <manifest.xml>]...      # repeatable; defaults to the repo scopes
```

## Inputs
- `--base` / `--head`: git refs whose per-file coverage is compared (required).
- `--base-report` / `--head-report`: mutation xunit reports for each ref (required).
- `--scope`: a mutation scope manifest; its `<file>` entries define "scoped" (repeatable).

## Outputs
- Exit `0`: no touched scoped file regressed (or only simplifications / zero-mutant).
- Exit `1`: at least one touched scoped file regressed or is missing coverage;
  stdout names each file with before/after killed/total/assertions.
- Exit `2`: usage error or an unreadable required report (fail closed).

## Determinism
- Verdict depends only on the two reports + `git diff --name-only base...head`.
- No timing, no host-load, no allowlist.

## Example
```bash
bash scripts/check_kill_set_non_regression.sh --base origin/master --head HEAD \
  --base-report base.xml --head-report head.xml
# => "kill_set_non_regression: REGRESSION lib/src/x.dart killed 30->6 (tests 30->6)"
```
