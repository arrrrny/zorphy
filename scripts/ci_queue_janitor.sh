#!/usr/bin/env bash
# ci_queue_janitor.sh — this repository's scheduled CI cleanup, as an adapter.
#
# The model lives in `zuraffa_ci` (`zci janitor`): one published implementation,
# a one-line adapter per repository, so the four repos cannot drift into four
# forked janitors. This file finds the engine, names this repository, and passes
# the flags through.
#
# Why a queue needs cleaning at all: `concurrency: cancel-in-progress` only
# covers a ref somebody pushed again. A run left behind by a rebase, a
# force-push, a deleted branch or a merge is never reached by it and keeps its
# runner slot — and every run record keeps its artifacts, which is the small
# quota that eventually fails an upload. `zci janitor` therefore has two passes:
#
#   cancel  an `in_progress` / `queued` / `waiting` run when its own branch has
#           a NEWER run, when its pull request is no longer open, or when it is
#           older than `--max-age-hours`. The newest run of a branch is kept
#           unless the pull-request or age rule applies: it is the verdict
#           somebody is waiting for.
#   delete  a `completed` run older than `--older-than` (30 days). The newest run
#           of each branch stays whatever its age, so the head verdict is still
#           readable, and a run that is not `completed` is never touched.
#
# Usage — the shape the scheduled workflows already call:
#   scripts/ci_queue_janitor.sh [--repo <owner/name>] [--owner <login>]
#                               [--dry-run] [--max-age-hours <n>]
#                               [--limit <n>]
#
# With neither `--repo` nor `--owner` the target defaults to $GITHUB_REPOSITORY.
# `--owner` without `--repo` cleans every repo that owner owns (account-wide):
# the local account scheduler uses that form. `--limit` becomes the engine's `--cap` (mutations per invocation,
# cancels first). `--max-age-hours` is forwarded to the engine when it knows
# the flag; an older engine falls back to supersession-only with a warning.
#
# Without --dry-run the plan is applied. The plan, its per-repo counts and one
# audit line per mutation all go to stderr, so a job log is the record of what
# the run touched.
#
# Where the engine comes from, in order:
#   1. $ZURAFFA_CI_PACKAGE        — an explicit checkout
#   2. a sibling ../zuraffa_ci    — the usual development layout
#   3. the published package      — `dart pub global activate` once, then run.
#      An activation that does not satisfy $ZURAFFA_CI_VERSION is replaced, so
#      an older engine another script installed is never reused silently.
#
# The engine call is bounded by $JANITOR_TIMEOUT_SECONDS (default 600): the
# engine's own HTTP timeout covers the send, not reading the response body.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.5.7}"
JANITOR_TIMEOUT_SECONDS="${JANITOR_TIMEOUT_SECONDS:-600}"

REPO=""
OWNER_ARG=""
DRY_RUN=0
CAP="${JANITOR_CAP:-1000}"
MAX_AGE_HOURS=0

while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO="$2"; shift 2 ;;
        --owner) OWNER_ARG="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --max-age-hours) MAX_AGE_HOURS="$2"; shift 2 ;;
        --limit) CAP="$2"; shift 2 ;;
        --cap) CAP="$2"; shift 2 ;;
        -h|--help) sed -n '2,47p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "ci_queue_janitor: unknown argument: $1" >&2; exit 2 ;;
    esac
done

# Default to the current repository only when neither --repo nor --owner is
# given. `--owner` without `--repo` is account-wide and must not be scoped by
# GITHUB_REPOSITORY (which CI sets), or the account-wide janitor would collapse
# to the current repo — see ci_queue_janitor_test.dart.
if [ -z "$REPO" ] && [ -z "$OWNER_ARG" ]; then
    REPO="${GITHUB_REPOSITORY:-}"
fi

[ -n "$REPO" ] || [ -n "$OWNER_ARG" ] || { echo "ci_queue_janitor: no --repo, --owner or GITHUB_REPOSITORY" >&2; exit 2; }
command -v dart >/dev/null 2>&1 || { echo "ci_queue_janitor: dart is required" >&2; exit 2; }
# The engine's own HTTP timeout bounds only the send, not the response body, so
# the whole call gets an external bound too. `timeout` is GNU coreutils
# (`gtimeout` on a macOS host); where neither exists the call is unbounded and
# says so rather than pretending.
TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
if [ -z "$TIMEOUT_BIN" ]; then
    echo "ci_queue_janitor: no timeout(1) on PATH; the engine call is unbounded" >&2
fi

# The whole engine call, bounded when timeout(1) exists.
engine() {
    if [ -n "$TIMEOUT_BIN" ]; then
        "$TIMEOUT_BIN" --kill-after=30 "$JANITOR_TIMEOUT_SECONDS" "$@"
    else
        "$@"
    fi
}

# Version arithmetic for the activation check below: is the activated release
# inside the pin's caret range? ^X.Y.Z = >=X.Y.Z and < the next incompatible
# release (the minor bump for 0.x, the patch for ^0.0.x, the major otherwise).
ge() { # $1 >= $2, as major.minor.patch
    local have_i want_i
    for i in 1 2 3; do
        have_i="$(printf '%s' "$1" | cut -d. -f"$i")"
        want_i="$(printf '%s' "$2" | cut -d. -f"$i")"
        have_i="${have_i%%[!0-9]*}"; have_i="${have_i:-0}"
        want_i="${want_i%%[!0-9]*}"; want_i="${want_i:-0}"
        [ "$have_i" -gt "$want_i" ] && return 0
        [ "$have_i" -lt "$want_i" ] && return 1
    done
    return 0
}
satisfies() { # $1 = activated, $2 = the ^X.Y.Z requirement
    # A prerelease never satisfies a caret pin: pub_semver sorts 0.4.0-dev.1
    # BELOW 0.4.0, while the numeric comparison would read it as 0.4.0.
    case "$1" in *-*) return 1 ;; esac
    local want="${2#^}" w_major w_rest w_minor w_patch upper
    w_major="${want%%.*}"
    w_rest="${want#*.}"; w_minor="${w_rest%%.*}"; w_patch="${w_rest#*.}"
    ge "$1" "$want" || return 1
    if [ "$w_major" -eq 0 ] && [ "$w_minor" -eq 0 ]; then
        upper="0.0.$((w_patch + 1))"
    elif [ "$w_major" -eq 0 ]; then
        upper="0.$((w_minor + 1)).0"
    else
        upper="$((w_major + 1)).0.0"
    fi
    ! ge "$1" "$upper"
}

if [ -n "$REPO" ]; then
    OWNER="${REPO%%/*}"
    NAME="${REPO##*/}"
else
    OWNER="$OWNER_ARG"
    NAME=""
fi
args=(janitor --owner "$OWNER" --older-than 30 --cap "$CAP")
if [ -n "$NAME" ]; then
    args+=(--repos "$OWNER/$NAME")
fi
if [ "$DRY_RUN" -eq 1 ]; then
    args+=(--dry-run)
else
    args+=(--yes)
fi

# `zci janitor` reads GITHUB_TOKEN, else `gh auth token`. In Actions the token
# arrives as GH_TOKEN, so promote it rather than depending on `gh` being logged
# in on the runner.
if [ -z "${GITHUB_TOKEN:-}" ] && [ -n "${GH_TOKEN:-}" ]; then
    export GITHUB_TOKEN="$GH_TOKEN"
fi

PACKAGE_DIR=""
if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
    PACKAGE_DIR="$ZURAFFA_CI_PACKAGE"
elif [ -f "$ROOT_DIR/../zuraffa_ci/pubspec.yaml" ]; then
    PACKAGE_DIR="$ROOT_DIR/../zuraffa_ci"
fi

set +e
if [ -n "$PACKAGE_DIR" ]; then
    if [ ! -f "$PACKAGE_DIR/pubspec.yaml" ]; then
        echo "ci_queue_janitor: no zuraffa_ci at $PACKAGE_DIR" >&2
        echo "ci_queue_janitor: unset ZURAFFA_CI_PACKAGE or point it at a checkout" >&2
        exit 2
    fi
    cd "$PACKAGE_DIR"
    echo "ci_queue_janitor: zuraffa_ci $(GIT_CEILING_DIRECTORIES="$PWD/.." git rev-parse --short HEAD 2>/dev/null || echo unknown)" >&2
    zci_cmd=(dart run zuraffa_ci:zci)
else
    # `dart pub global activate` accepts the whole pub constraint grammar, but
    # satisfies() judges a caret pin only. Any other shape would reach its
    # arithmetic, abort the enclosing `if`, and silently keep a stale
    # activation. Only this path reads the pin; a checkout ignores it.
    if ! [[ "$CI_VERSION" =~ ^\^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
        echo "ci_queue_janitor: ZURAFFA_CI_VERSION must be a caret pin like ^0.4.0 (got: $CI_VERSION)" >&2
        exit 2
    fi
    activated="$(dart pub global list 2>/dev/null | awk '$1=="zuraffa_ci"{print $2; exit}')"
    # `scripts/local_ci.sh` activates the same package. Reusing whatever it left
    # behind would run an engine that predates this adapter, so the version is
    # checked against the pin, not merely for presence.
    if [ -z "$activated" ] || ! satisfies "$activated" "$CI_VERSION"; then
        echo "ci_queue_janitor: activating zuraffa_ci $CI_VERSION (had ${activated:-none})" >&2
        dart pub global activate zuraffa_ci "$CI_VERSION"
    fi
    zci_cmd=(dart pub global run zuraffa_ci:zci)
fi
# Forward --max-age-hours only when the engine knows it: a newly merged adapter
# must not fail its scheduled run on an engine release that predates the flag.
if [ "$MAX_AGE_HOURS" != "0" ]; then
    if engine "${zci_cmd[@]}" janitor --help 2>/dev/null | grep -q -- '--max-age-hours'; then
        args+=(--max-age-hours "$MAX_AGE_HOURS")
    else
        echo "ci_queue_janitor: the engine does not support --max-age-hours; the age rule is skipped" >&2
    fi
fi
engine "${zci_cmd[@]}" "${args[@]}"
status=$?
set -e

# Exit 3 means the shared rate budget was at its floor: the pass stopped early to
# protect the release train, not because this repository is broken. A scheduled
# housekeeping job should say so and stay green. Cancellations and deletions can
# already have happened before the floor, so the engine's mutation summary above
# is the record of them.
if [ "$status" -eq 3 ]; then
    echo "::warning::janitor stopped at the rate floor; processing stopped early and anything already cancelled or deleted is in the engine's mutation summary above"
    exit 0
fi
# 124 = timeout(1) sent TERM; 137 = it had to send KILL after --kill-after.
if [ "$status" -eq 124 ] || [ "$status" -eq 137 ]; then
    echo "ci_queue_janitor: engine exceeded ${JANITOR_TIMEOUT_SECONDS}s and was terminated" >&2
fi
exit "$status"
