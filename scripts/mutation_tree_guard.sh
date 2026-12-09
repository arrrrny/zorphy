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
# A guard that cannot read the tree must not call it clean. `--root` is
# validated as a git work tree up front (exit 2 when it is not, or is not a
# directory), and a `git status` that fails below is reported as "cannot tell" —
# 3 from `--check`/`--exec`, 4 from `--restore` — never as the clean branch. A
# sweep whose mutant cannot be undone is not started, and a sweep that ran is
# never described as restored.
#
# Exit codes: 0 = clean, 2 = usage error (or an unusable `--root`),
# 3 = already dirty (refused to start) or cannot tell, 4 = could not restore.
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
        --root)
            [ $# -ge 2 ] || usage
            ROOT="$2"; shift 2 ;;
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
if ! RESOLVED="$(cd "$ROOT" 2>/dev/null && pwd)"; then
    echo "$PROG: --root \"$ROOT\" is not a directory — a sweep there cannot be undone" >&2
    exit 2
fi
ROOT="$RESOLVED"
git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 || {
    echo "$PROG: $ROOT is not a git work tree — a sweep there cannot be undone" >&2
    exit 2
}

git_() { git -C "$ROOT" "$@"; }

# Every modified file under the swept [paths], one repo-relative path per line.
# `git status --porcelain` is the only authority: an index-only edit and a
# worktree edit are both "the file a sweep is about to overwrite is not the
# committed one", and both are what a leftover mutant looks like.
#
# -z, and no shell-style decoding: the default (quoted) listing octal-escapes a
# non-ASCII path, and the escaped spelling is not the file git checkout needs
# back. In -z a rename/copy entry is followed by its source path, which is
# consumed and dropped.
#
# git's stderr is NOT swallowed and its failure IS propagated: an empty listing
# from a broken `git status` is indistinguishable from a clean tree, so every
# caller below reports the failure as "cannot tell" rather than taking the
# clean branch. The listing is spooled to a file because a command substitution
# cannot carry NUL bytes.
modified_files() {
    local listing entry status path
    listing="$(mktemp)" || return 1
    if ! git_ status --porcelain -z -- "$@" > "$listing"; then
        rm -f "$listing"
        return 1
    fi
    while IFS= read -r -d '' entry; do
        status="${entry:0:2}"
        path="${entry:3}"
        case "$status" in
            R*|C*) IFS= read -r -d '' _source || true ;;
        esac
        printf '%s\n' "$path"
    done < "$listing"
    rm -f "$listing"
}

refuse_dirty() {
    local files
    if ! files="$(modified_files "${PATHS[@]}")"; then
        echo "$PROG: FAIL — git status failed in $ROOT; cannot tell whether the swept tree is clean" >&2
        return 3
    fi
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
    if ! files="$(modified_files "${PATHS[@]}")"; then
        echo "$PROG: FAIL — git status failed in $ROOT; cannot tell what a sweep left behind" >&2
        return 4
    fi
    [ -n "$files" ] || return 0
    printf '%s\n' "$files" | while IFS= read -r file; do
        git_ checkout -- "$file" 2>/dev/null || true
    done
    if ! files="$(modified_files "${PATHS[@]}")"; then
        echo "$PROG: FAIL — git status failed in $ROOT after the restore; cannot tell what is left" >&2
        return 4
    fi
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
    [ "$CHILD" -ne 0 ] || return 0
    # The child leads its own process group (monitor mode below), so the
    # signal reaches the whole sweep: a `bash -c '...; sleep 60'` command does
    # not die on INT while its `sleep` survives, it dies with it.
    kill -s "$1" -- "-$CHILD" 2>/dev/null || kill -s "$1" "$CHILD" 2>/dev/null
    return 0
}
trap 'forward TERM' TERM
trap 'forward INT' INT
trap 'forward HUP' HUP

# Monitor mode for the launch: an asynchronous command in a shell WITHOUT job
# control inherits SIGINT and SIGQUIT as IGNORED, so a forwarded INT would not
# stop it. With job control the child gets the default dispositions (and its
# own process group, which `forward` uses).
set -m
"${COMMAND[@]}" &
CHILD=$!
set +m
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
