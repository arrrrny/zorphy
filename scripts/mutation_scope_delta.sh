#!/usr/bin/env bash
# Does this diff change WHAT the mutation sweep judges?
#
# One authority for the question. It used to be answered twice, inline in
# `.github/workflows/ci.yaml`: the aggregate job matched source trees plus the
# scope manifest, the backlog registry and the probe record, while each shard job
# matched source trees plus the scope manifest only — two regexes over the same
# diff, free to disagree. This script is that decision, named, tested
# (`zorphy/test/release/mutation_scope_delta_test.dart`) and called from both
# jobs.
#
# A scope manifest is not the file set. `zorphy/mutation-scope.xml` groups its
# entries and edits their comments, and reordering or re-indenting it changes no
# mutant: arrrrny/zorphy#817 touches only blank lines and one entry's position, so
# the old filename match scheduled sixteen shard sweeps — roughly 24 shard-hours —
# to re-prove 2,564 mutants that both sides of the diff judge identically. The
# manifest therefore counts only when its `<file>` set or its `<commands>` block
# actually differs from the base's.
#
# Usage:
#   scripts/mutation_scope_delta.sh <base-ref> [manifest ...]
#     Exit 0 and print `required=true` when the diff `base...HEAD` changes what is
#     judged; print `required=false` when it cannot. Exits 2 when the base ref is
#     unresolvable — a gate that cannot read its own diff must not answer "no".
#
# Defaults: every manifest in the fleet's two shaped packages.
set -euo pipefail

# The manifest paths and the diff base belong to the caller's repository, not to
# this script's location: a test builds a throwaway repo and runs the script
# there. CI invokes it from the repository root, which is what the defaults name.
if [ $# -lt 1 ]; then
    echo "usage: mutation_scope_delta.sh <base-ref> [manifest ...]" >&2
    exit 2
fi

base="$1"
shift

if [ $# -gt 0 ]; then
    manifests=("$@")
else
    manifests=(zorphy/mutation-scope.xml zorphy_migrator/mutation-scope.xml)
fi

if ! git rev-parse --verify -q "$base^{commit}" >/dev/null; then
    echo "mutation_scope_delta: cannot resolve base ref '$base'" >&2
    exit 2
fi

changed="$(git diff --name-only "$base"...HEAD || true)"

# Files whose content IS the verdict: a change here can introduce or remove a
# mutant, or change the meaning of the sweep itself.
gated='^(zorphy/lib/|zorphy_annotation/lib/|zorphy_migrator/lib/|zorphy/mutation-sweep-backlog\.txt|zorphy/mutation-exclusion-probes\.txt|scripts/mutation_gate\.sh|scripts/mutation_test_command\.sh|scripts/mutation_tree_guard\.sh)'

if printf '%s\n' "$changed" | grep -Eq "$gated"; then
    echo "required=true"
    echo "mutation_scope_delta: a gated source, registry or gate script changed" >&2
    exit 0
fi

# A manifest counts only when what it judges changed. `grep -o` on both sides, in
# the same C collation, so the comparison is over the set rather than its layout;
# `|| true` because a manifest with no `<commands>` block is legal and `grep`
# exits 1 on no match under `set -e`.
for manifest in "${manifests[@]}"; do
    if ! printf '%s\n' "$changed" | grep -qx "$manifest"; then
        continue
    fi
    files_before="$(git show "$base:$manifest" 2>/dev/null \
        | grep -o '<file>[^<]*</file>' | LC_ALL=C sort || true)"
    files_after="$(grep -o '<file>[^<]*</file>' "$manifest" | LC_ALL=C sort || true)"
    commands_before="$(git show "$base:$manifest" 2>/dev/null \
        | sed -n '/<commands>/,/<\/commands>/p' || true)"
    commands_after="$(sed -n '/<commands>/,/<\/commands>/p' "$manifest" || true)"
    if [ "$files_before" != "$files_after" ]; then
        echo "required=true"
        echo "mutation_scope_delta: $manifest judges a different file set" >&2
        exit 0
    fi
    if [ "$commands_before" != "$commands_after" ]; then
        echo "required=true"
        echo "mutation_scope_delta: $manifest runs a different test command" >&2
        exit 0
    fi
    echo "mutation_scope_delta: $manifest changed, but it judges the same files by the same command" >&2
done

echo "required=false"
exit 0
