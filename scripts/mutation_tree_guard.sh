#!/usr/bin/env bash
# The swept tree is clean before a sweep and clean again after it (issue #820).
#
# `mutation_test` writes each mutant into the REAL source file, runs the
# command, then rewrites the original. Termination between those two writes
# skips the restore — a timeout, a `Ctrl-C`, a bounded-command wrapper sending
# SIGTERM — and the mutant stays in the tracked tree, indistinguishable from an
# author's edit. A *completed* sweep leaves its last mutant behind the same way.
#
# That is worse than a dirty tree: a restarted sweep reads the leftover mutant
# as the ORIGINAL, then reports the real source line as an undetected mutation
# of it, so a reader who trusts the report goes looking for a defect in code
# that was never tested (the row-66 report in the issue).
#
# This script owns that contract, for every sweep driver in the repo:
#
#   mutation_tree_guard.sh [--root <dir>] --check   <path>…
#       Refuse to START on a swept tree that is already modified. The paths are
#       the ones a sweep will write into (`--lib-path`, a manifest slice), and
#       a dirty tree is exactly the state a restarted sweep inherits. Exits 3,
#       naming every modified file — dirt outside those paths is not the
#       sweep's business and is ignored.
#
#   mutation_tree_guard.sh [--root <dir>] --restore <path>…
#       Put the swept paths back from git, then assert they ARE back. Runs on
#       the normal exit path as well as the interrupted one, because a
#       completed sweep leaves the last mutant too. Exits 4 — fail closed,
#       naming the path — when a path cannot be restored (an untracked file
#       under a swept tree has no commit to restore from).
#
#   mutation_tree_guard.sh [--root <dir>] --exec <path>… -- <command>…
#       Check, run the command, restore, and exit with the command's status.
#       SIGTERM/INT/HUP are forwarded to the command so an interrupt still
#       unwinds here and the restore still happens; the guard then reports the
#       interrupted status (143 for SIGTERM) rather than success.
#
# `<path>` values are repo-relative (how the gate spells `--lib-path`, and how
# a manifest spells its slice), resolved against `--root` — git's own
# `-C <root>` makes them root-relative no matter which directory the caller
# stands in.
#
# Exit codes: 0 = clean, 2 = usage error, 3 = already dirty (refused to start),
# 4 = could not restore.
set -uo pipefail

PROG="mutation_tree_guard"

usage() {
    cat >&2 <<'USAGE'
usage: mutation_tree_guard.sh [--root <dir>] --check   <path>…
       mutation_tree_guard.sh [--root <dir>] --restore <path>…
       mutation_tree_guard.sh [--root <dir>] --exec    <path>… -- <command>…
USAGE
    exit 2
}

ROOT=""
MODE=""
PATHS=()
COMMAND=()
while [ $# -gt 0 ]; do
    case "$1" in
        --root) ROOT="$2"; shift 2 ;;
        --check|--restore)
            [ -z "$MODE" ] || usage
            MODE="${1#--}"; shift ;;
        --exec)
            [ -z "$MODE" ] || usage
            MODE="exec"; shift ;;
        --)
            shift
            COMMAND=("$@")
            break ;;
        -*) usage ;;
        *)
            PATHS+=("$1"); shift ;;
    esac
done

[ -n "$MODE" ] || usage
if [ "${#PATHS[@]}" -eq 0 ]; then
    echo "$PROG: no swept paths given — a guard over nothing guards nothing" >&2
    exit 2
fi
if [ "$MODE" = "exec" ] && [ "${#COMMAND[@]}" -eq 0 ]; then
    echo "$PROG: --exec needs a command after -- " >&2
    exit 2
fi
if [ -z "$ROOT" ]; then
    ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || {
        echo "$PROG: not inside a git work tree — pass --root <dir>" >&2
        exit 2
    }
fi
ROOT="$(cd "$ROOT" && pwd)"

git_() { git -C "$ROOT" "$@"; }

# Every modified file under the swept [paths], one repo-relative path per line.
# `git status --porcelain` is the only authority: an index-only edit and a
# worktree edit are both "the file a sweep is about to overwrite is not the
# committed one", and both are what a leftover mutant looks like.
modified_files() {
    git_ status --porcelain -- "$@" 2>/dev/null \
        | sed -e 's/^...//' -e 's/^.* -> //' -e 's/^"\(.*\)"$/\1/'
}

refuse_dirty() {
    local files
    files="$(modified_files "${PATHS[@]}")"
    [ -n "$files" ] || return 0
    {
        echo "$PROG: FAIL — the swept tree is already modified, refusing to sweep"
        printf '%s\n' "$files" | sed 's/^/    /'
        echo "  A leftover mutant reads as the ORIGINAL and the real source is then"
        echo "  reported as a survivor. Restore it before sweeping:"
        printf '%s\n' "$files" | while IFS= read -r file; do
            echo "    git -C $ROOT checkout -- $file"
        done
    } >&2
    return 3
}

restore_paths() {
    local files
    files="$(modified_files "${PATHS[@]}")"
    [ -n "$files" ] || return 0
    printf '%s\n' "$files" | while IFS= read -r file; do
        git_ checkout -- "$file" 2>/dev/null || true
    done
    files="$(modified_files "${PATHS[@]}")"
    [ -n "$files" ] || {
        echo "$PROG: restored the swept tree from git" >&2
        return 0
    }
    {
        echo "$PROG: FAIL — could not restore the swept tree"
        printf '%s\n' "$files" | sed 's/^/    /'
        echo "  These paths are still modified and a sweep's mutant may be among"
        echo "  them; nothing here can tell an author's edit from a survivor."
    } >&2
    return 4
}

if [ "$MODE" = "check" ]; then
    refuse_dirty
    exit $?
fi

if [ "$MODE" = "restore" ]; then
    restore_paths
    exit $?
fi

refuse_dirty || exit $?

CHILD=0
forward() {
    [ "$CHILD" -ne 0 ] && kill -s "$1" "$CHILD" 2>/dev/null
    return 0
}
trap 'forward TERM' TERM
trap 'forward INT' INT
trap 'forward HUP' HUP

"${COMMAND[@]}" &
CHILD=$!
STATUS=0
while :; do
    STATUS=0
    wait "$CHILD" || STATUS=$?
    # A trapped signal interrupts `wait` (128+n) while the command is still
    # running: it was forwarded above, so wait for it to finish and report its
    # own status instead of the signal that hit the guard.
    kill -0 "$CHILD" 2>/dev/null && continue
    break
done

RESTORE_STATUS=0
restore_paths || RESTORE_STATUS=$?
if [ "$RESTORE_STATUS" -ne 0 ]; then
    echo "$PROG: the sweep exited $STATUS before the tree was restored" >&2
    exit "$RESTORE_STATUS"
fi
exit "$STATUS"
