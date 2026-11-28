#!/usr/bin/env bash
# check_lib_src_tree.sh — pre-publish guard against SILENT internal-module
# deletions (issue #358).
#
# `3.0.0-dev.6` ("enterprise remediation + hygiene") dropped
# `zorphy/lib/src/merge/` with no changelog callout and no deprecation window.
# The module was never a public `zorphy.dart` export, so consumers reaching it
# through `implementation_imports` (e.g. zuraffa's `smart_merge_writer.dart`,
# which imports `MergeMode`/`MergeOrchestrator`) broke at compile time on a
# routine constraint bump. "Internal" is not "safe to delete silently": the
# fleet documents `implementation_imports` as a supported pattern, so a deleted
# `lib/src` file is a de-facto breaking change.
#
# This guard diffs the previous release tag's `lib/src` tree against the
# release tree and FAILS when any file under a package's `lib/src/` was
# deleted. A silent deletion becomes a visible, release-blocking one.
#
# The previous release tag is the highest `v*` tag (the `zorphy` package's
# release tags — `annotation-v*` / `migrator-v*` are filtered out) reachable in
# the clone. Pass an explicit ref to override it:
#
#   bash scripts/check_lib_src_tree.sh [previous-ref]
#
# A deliberate deletion is still possible, but only loudly: set
# `ZORPHY_ALLOW_LIB_SRC_DELETIONS=1` to acknowledge it. The override does NOT
# rewrite the changelog for you — name the removal and its replacement path in
# the release notes yourself (the second half of issue #358's proposal).
#
# Usage: bash scripts/check_lib_src_tree.sh [previous-ref]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREVIOUS="${1:-}"

# The package `lib/src` trees whose internal modules consumers may reach via
# implementation_imports. A deletion under any of these is release-blocking.
LIB_SRC_PATHS=(
    "zorphy/lib/src"
    "zorphy_annotation/lib/src"
    "zorphy_migrator/lib/src"
)

if [ -z "$PREVIOUS" ]; then
    # Highest `v*` release tag (zorphy package). `annotation-v*` and
    # `migrator-v*` do not match the `v*` glob, so they are excluded already.
    PREVIOUS="$(git -C "$ROOT_DIR" tag --list 'v*' --sort=-v:refname 2>/dev/null \
        | head -n 1 || true)"
fi

if [ -z "$PREVIOUS" ]; then
    echo "  ⚠️  No previous v* release tag found — skipping lib/src tree-diff guard"
    exit 0
fi

# Files present in the previous tag but deleted by the release tree, scoped to
# the package lib/src trees. --diff-filter=D selects deletions only.
DELETED="$(git -C "$ROOT_DIR" diff --diff-filter=D --name-only \
    "$PREVIOUS..HEAD" -- "${LIB_SRC_PATHS[@]}" 2>/dev/null || true)"

if [ -z "$DELETED" ]; then
    echo "OK: no lib/src files deleted since $PREVIOUS"
    exit 0
fi

if [ "${ZORPHY_ALLOW_LIB_SRC_DELETIONS:-}" = "1" ]; then
    echo "⚠️  ALLOWED (ZORPHY_ALLOW_LIB_SRC_DELETIONS=1) — lib/src deletions since $PREVIOUS:"
    printf '%s\n' "$DELETED" | sed 's/^/    /'
    echo "    Remember to name each removal and its replacement path in the changelog (#358)."
    exit 0
fi

echo "ERROR: the release deletes internal lib/src files since $PREVIOUS — these are"
echo "       de-facto breaking for implementation_imports consumers (#358):"
printf '%s\n' "$DELETED" | sed 's/^/    /'
echo "       Restore them, or re-home the symbols and set"
echo "       ZORPHY_ALLOW_LIB_SRC_DELETIONS=1 AND name the removal + replacement in the changelog."
exit 1