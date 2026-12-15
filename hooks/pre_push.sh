#!/bin/sh
# pre-push hook, registered by hooksman (`dart run hooksman register`).
#
# This stays a SHELL hook on purpose: hooksman's ShellTask does not forward
# stdin to its commands, and scripts/check_stacked_pr_integrity.sh reads git's
# pushed-ref lines from stdin. The refs are buffered first so the quick guard
# below cannot consume them.
#
# Bypass after re-targeting the orphaned PRs:
#   STACK_REBASE_OK=1 git push --force-with-lease ...
set -eu

refs="$(mktemp "${TMPDIR:-/tmp}/zorphy-pre-push-refs.XXXXXX")"
trap 'rm -f "$refs"' EXIT
cat > "$refs"

# Quick release guard through the monorepo scripts.yaml, when sip is present.
if command -v sip >/dev/null 2>&1; then
  sip run ci quick --bail
else
  echo "pre-push: sip not found; skipping the quick release guard" >&2
fi

bash scripts/check_stacked_pr_integrity.sh < "$refs"
