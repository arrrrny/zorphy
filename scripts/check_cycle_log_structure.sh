#!/usr/bin/env bash
# check_cycle_log_structure.sh — structural gate for `specs/*/tdd/cycle-log.md`.
#
# The cycle logs are the TDD record the other gates read, and they are written by
# appending a new `## Cycle` heading at an anchor point while the body is
# appended somewhere else. That has silently corrupted the record twice —
# #595 (row 63) and #597 (row 65) each inserted a heading whose body, RED
# evidence and rationale landed inside row 60's section, evicting row 60's own
# `r60-out` evidence (#832, relocated back by #855). `tdd_artifact_gate.sh`
# cannot see that: it only asserts a `**RED evidence**` marker was ADDED for a
# `lib/` change, so an empty section, a section carrying another row's tokens,
# or a rationale orphaned under an unrelated heading all pass it.
#
# Two structural rules, deterministic and LLM-free:
#
#   1. Every `## Cycle` heading owns a non-empty body before the next `##`
#      heading. A heading followed immediately by another heading records
#      nothing and is the signature of a spliced shipment.
#   2. A section may not carry another row's sweep tokens — nor may its own
#      heading, which is where those tokens carry the traceability. A token is
#      `r<N>-` (e.g. `r63-out`, `r63-focus.xml`), and it starts on a boundary:
#      the `r63-` embedded in an artifact name such as `doctor63-out` is part of
#      that name, not row 63's evidence. A token is FOREIGN when `<N>` is a row
#      declared by a `## Cycle` heading in the same log — another row's
#      evidence — and is not this section's own row. Tokens naming a PR rather
#      than a row (`r814-` in row 66's "corrected by #814" section) are not row
#      tokens and are never foreign.
#
# Usage:
#   bash scripts/check_cycle_log_structure.sh [<cycle-log.md>…]
#
# With no arguments it checks every cycle-log under the current directory
# across all three recognized trees — root `specs/`, `zorphy/specs/` and
# `zorphy_annotation/specs/` (CI runs it from the repo root). The artifact gate
# (#1404) now accepts logs under the package-local trees, so this check must
# cover them too or a package-local log could pass both while being structurally
# broken.
#
# Exit 0 = pass. Exit 1 = a structural defect (every defect is printed with its
# file:line). Exit 2 = cannot evaluate (no cycle-log to check, or a file that
# cannot be read) — a gate that cannot see its input must never report a pass.
set -euo pipefail

ROOT_DIR="$(pwd)"

if [ $# -gt 0 ]; then
    LOGS=("$@")
else
    # `nullglob` so an unmatched glob expands to nothing instead of a literal
    # path that would then read as a missing file.
    shopt -s nullglob
    LOGS=(specs/*/tdd/cycle-log.md zorphy/specs/*/tdd/cycle-log.md zorphy_annotation/specs/*/tdd/cycle-log.md)
    shopt -u nullglob
fi

if [ ${#LOGS[@]} -eq 0 ]; then
    echo "check_cycle_log_structure: FAIL — no cycle-log.md under specs/, zorphy/specs/ or zorphy_annotation/specs/ to check." >&2
    echo "  Run this from the repository root, or name the logs explicitly." >&2
    exit 2
fi

# The structural analysis, as one awk program over one log. Section state is
# reset at every `##` heading; `declared` carries every row number some heading
# in this file declares, so a token naming a row is judged against it.
read -r -d '' AWK_PROG <<'AWK' || true
function fail(line, message) {
    printf "%s:%d: %s\n", FILENAME, line, message
    defects++
}
# Every `r<N>-` token in `text`, consumed left to right, keyed by row number;
# `tok_line` remembers the line that row's first token appeared on. A token only
# starts after a non-identifier character, so the `r63-` embedded in an artifact
# name such as `doctor63-out` is part of that name and NOT row 63's evidence,
# while the `/tmp/` prefix in `/tmp/r63-out` still makes it one. The sentinel
# supplies that boundary for a token at the very start of the line.
function scan(text, line,    rest, matched, t) {
    rest = "\001" text
    while (match(rest, /[^A-Za-z0-9_]r[0-9]+-/)) {
        matched = substr(rest, RSTART, RLENGTH)
        # `rest` always begins with a non-identifier character — the sentinel
        # above, then the dash that ended the previous token — so the boundary
        # character is always inside the match and the digits start at index 3.
        t = substr(matched, 3, length(matched) - 3)
        if (!(t in tok))
            tok_line[t] = line
        tok[t]++
        # Consume the token but keep its trailing `-`: that dash is the boundary
        # character the NEXT token needs when two tokens are adjacent.
        rest = substr(rest, RSTART + RLENGTH - 1)
    }
}
function flush() {
    if (have) {
        if (!body)
            fail(head_line, "empty section — heading owns no body before the next one: " head_name)
        for (t in tok)
            if (t != own && (t in declared))
                fail(tok_line[t], "section for row " (own == "" ? "(none)" : own) \
                    " carries row " t "'s evidence token '" t "-' (" tok[t] " occurrence(s))")
        split("", tok)
        split("", tok_line)
    }
    have = 0
    body = 0
    own = ""
}
BEGIN {
    n = split(declared_rows, rows, " ")
    for (i = 1; i <= n; i++)
        if (rows[i] != "")
            declared[rows[i]] = 1
    defects = 0
    have = 0
}
/^## / {
    flush()
    if ($0 ~ /^## Cycle/) {
        have = 1
        head_line = FNR
        head_name = $0
        if (match($0, /\(row [0-9]+/))
            own = substr($0, RSTART + 5, RLENGTH - 5)
        # The heading carries this row's traceability, so a foreign token in it
        # misroutes the record exactly as a body token does — scan it too. It is
        # NOT body content: a heading followed by another heading still records
        # nothing.
        scan($0, FNR)
    }
    next
}
{
    if (!have)
        next
    if ($0 ~ /[^[:space:]]/)
        body = 1
    scan($0, FNR)
}
END {
    flush()
    exit (defects > 0 ? 1 : 0)
}
AWK

DEFECTS=0
for log in "${LOGS[@]}"; do
    if [ ! -r "$log" ]; then
        echo "check_cycle_log_structure: FAIL — cannot read $log" >&2
        exit 2
    fi

    # Pass 1: every row number a `## Cycle` heading in this log declares.
    DECLARED_ROWS="$(
        awk '
            /^## / && /^## Cycle/ && match($0, /\(row [0-9]+/) {
                print substr($0, RSTART + 5, RLENGTH - 5)
            }
        ' "$log" | sort -u | tr '\n' ' '
    )"

    # Pass 2: the two structural rules.
    if ! awk -v declared_rows="$DECLARED_ROWS" "$AWK_PROG" "$log"; then
        DEFECTS=$((DEFECTS + 1))
    fi
done

if [ "$DEFECTS" -gt 0 ]; then
    echo "check_cycle_log_structure: FAIL — $DEFECTS cycle log(s) with structural defects." >&2
    echo "  Each row's body, evidence and rationale belong under that row's own" >&2
    echo "  heading. Relocate the body; do not re-ship over a sibling section." >&2
    exit 1
fi

echo "check_cycle_log_structure: pass — every ## Cycle heading owns its body and no section carries another row's evidence (${#LOGS[@]} log(s), root $ROOT_DIR)"
exit 0
