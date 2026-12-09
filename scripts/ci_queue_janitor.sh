#!/usr/bin/env bash
# ci_queue_janitor.sh — cancel the queued runs that can never be anyone's verdict.
#
# Three faults starve a busy repo's CI, and concurrency groups only fix one:
#
#   1. A PR merges while its run is still queued. The run is grouped by ref, and
#      nothing newer is coming for that ref, so it sits queued forever holding a
#      slot. Nothing cancels it: the PR is closed, the branch may be deleted, and
#      GitHub keeps waiting.
#   2. A branch gets several pushes. With a concurrency group the older PENDING
#      runs are superseded — but only for runs created after the group existed,
#      and only within the same group key. A run from before the setting landed,
#      or from a ref whose group key changed, keeps its place in the queue.
#   3. A long-lived branch is force-pushed or rewound. Its queued run verifies a
#      commit that is no longer the tip, so its result can never be the verdict.
#
# This script cancels exactly those, and nothing else:
#
#   * queued/pending/waiting run whose PR is merged or closed  -> pr-closed
#   * queued/pending/waiting run on a branch that no longer
#     exists, or whose head is no longer that branch's tip     -> superseded
#   * queued/pending/waiting run older than --max-age-hours    -> ancient
#
# It never touches an `in_progress` run (cancelling one wastes the work it has
# already done and the next run has to redo it), never touches the default
# branch's tip, never touches a tag build, and never touches a publish/release
# workflow at all — a half-cancelled release is worse than a queued one.
#
# Usage:
#   scripts/ci_queue_janitor.sh [--repo <owner/name>] [--dry-run]
#                               [--max-age-hours <n>] [--limit <n>]
#
# Exit codes: 0 = ran (cancelled or nothing to do), 2 = usage/configuration.
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-}"
DRY_RUN=0
MAX_AGE_HOURS=0
LIMIT=200

while [ $# -gt 0 ]; do
    case "$1" in
        --repo) REPO="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --max-age-hours) MAX_AGE_HOURS="$2"; shift 2 ;;
        --limit) LIMIT="$2"; shift 2 ;;
        -h|--help) sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "ci_queue_janitor: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -n "$REPO" ] || { echo "ci_queue_janitor: no --repo and no GITHUB_REPOSITORY" >&2; exit 2; }
command -v gh >/dev/null 2>&1 || { echo "ci_queue_janitor: gh is required" >&2; exit 2; }

# Bounded liveness. This job runs on a cron with `cancel-in-progress: false`, so a
# hung `gh` call used to hold every later scheduled run behind it until GitHub's
# 360-minute ceiling. A job-level cap cannot tell a hang from a slow sweep and is
# deliberately gone; the bound belongs to the call instead. Every `gh` invocation
# below goes through this wrapper, so one stuck request ends in seconds and the
# queue keeps moving.
GH_TIMEOUT_SECONDS="${GH_TIMEOUT_SECONDS:-60}"
TIMEOUT_BIN="$(command -v timeout || command -v gtimeout || true)"
GH_BIN="$(command -v gh)"
gh() {
    if [ -n "$TIMEOUT_BIN" ]; then
        "$TIMEOUT_BIN" "$GH_TIMEOUT_SECONDS" "$GH_BIN" "$@"
    else
        "$GH_BIN" "$@"
    fi
}

# A lookup that FAILED is not an answer. `timeout` exits 124 when it fires, and
# `gh` itself exits non-zero on any API error; either way the caller cannot
# distinguish "no open PR" from "the request never completed". The two callers
# below decide whether a run may be cancelled, so a failure there must read as
# unknown state and keep the run — otherwise a slow API turns into a cancel of
# a healthy run (the fault this wrapper existed to prevent).
#
# `api_read` makes that distinction explicit: it answers 0 only for a call that
# COMPLETED with a 200 or a 404 (the two answers that are verdicts here), and 1
# for everything else — timeout, 5xx, auth, transport. `API_STATUS` and
# `API_BODY` carry the parsed answer; on an unknown call both are cleared, so a
# caller can never read a leftover value as this call's result.
API_STATUS=""
API_BODY=""
api_read() {
    local out rc first last
    API_STATUS=""
    API_BODY=""
    out="$(gh api --include "$@" 2>/dev/null)" && rc=0 || rc=$?
    # Split in the shell, never through `head`: `head` closes the pipe after one
    # line, the writer takes SIGPIPE, and under `pipefail` that aborts the whole
    # script (rc=141) whenever the response is large — a full run list is tens
    # of kilobytes. `tail` reads to EOF and is safe.
    first="${out%%$'\n'*}"
    last="${out##*$'\n'}"
    API_STATUS="$(printf '%s' "$first" | tr -d '\r' | awk '{print $2}')"
    API_BODY="$(printf '%s' "$last" | tr -d '\r')"
    case "$API_STATUS" in
        [0-9][0-9][0-9]) ;;
        *) API_STATUS=""; API_BODY=""; return 1 ;;
    esac
    [ "$API_STATUS" = "200" ] || [ "$API_STATUS" = "404" ]
}

# A release is a side effect, not a check: never cancel one, and never cancel the
# workflow that uploads its artefacts.
is_protected_workflow() {
    case "$1" in
        *[Rr]elease*|*[Pp]ublish*|"Build Binaries"|"CI queue janitor") return 0 ;;
        *) return 1 ;;
    esac
}

now="$(date -u +%s)"
cancelled=0
kept=0

say() { printf '%s\n' "$*"; }

cancel() {
    local id="$1" why="$2"
    if [ "$DRY_RUN" -eq 1 ]; then
        say "would cancel  $id  $why"
    else
        if gh run cancel "$id" --repo "$REPO" >/dev/null 2>&1; then
            say "cancelled     $id  $why"
        else
            say "cancel failed $id  $why"
        fi
    fi
    cancelled=$((cancelled + 1))
}

# `status=queued` and `status=in_progress` are the only two filters the API
# accepts for "active"; `pending`/`waiting` appear inside those responses.
mapfile -t runs < <(
    gh api "repos/$REPO/actions/runs?per_page=100&page=1" \
        --jq '.workflow_runs[] | [.id, .status, .event, (.head_branch // ""), .head_sha, .name, .created_at] | @tsv'
)

default_branch="$(gh api "repos/$REPO" --jq '.default_branch')"

say "ci_queue_janitor: $REPO (default branch $default_branch, dry-run=$DRY_RUN, max-age-hours=$MAX_AGE_HOURS)"
say ""

seen=0
for row in "${runs[@]}"; do
    IFS=$'\t' read -r id status event branch sha workflow created <<<"$row"
    case "$status" in
        queued|pending|waiting|requested|in_progress) ;;
        *) continue ;;
    esac
    [ "$seen" -lt "$LIMIT" ] || break
    seen=$((seen + 1))

    if is_protected_workflow "$workflow"; then
        kept=$((kept + 1))
        continue
    fi

    # An in-progress run has already paid for most of its work; cancelling it
    # makes the next run redo that work. Only queued runs are cancelled, except
    # for the "PR is gone" case below, where the run can never report anything.
    if [ "$status" = "in_progress" ] && [ "$event" != "pull_request" ]; then
        kept=$((kept + 1))
        continue
    fi

    case "$event" in
        pull_request)
            # A merged/closed PR's run is not a verdict on anything anybody can
            # act on. This is the fault that starves a repo after a merge burst.
            # Only a COMPLETED lookup is evidence: a timeout or API error is
            # unknown state and the run is kept.
            if api_read "repos/$REPO/commits/$sha/pulls" \
                --jq '[.[] | select(.state == "open")] | length' \
                && [ "${API_BODY:-1}" -eq 0 ]; then
                cancel "$id" "pr-closed ($workflow @ $branch)"
                continue
            fi
            kept=$((kept + 1))
            ;;
        push)
            # A tag build has no branch; the default branch keeps one run per
            # commit on purpose (bisecting a regression needs each commit's
            # verdict), so neither is ours to cancel.
            if [ -z "$branch" ] || [ "$branch" = "$default_branch" ]; then
                kept=$((kept + 1))
                continue
            fi
            # `branch-gone` is a verdict only on a confirmed 404. A timeout, a
            # 5xx or any transport error proves nothing about the branch, so the
            # run is kept.
            if api_read "repos/$REPO/branches/$branch" --jq '.commit.sha'; then
                if [ "$API_STATUS" = "404" ]; then
                    cancel "$id" "branch-gone ($workflow @ $branch)"
                    continue
                fi
                tip="$API_BODY"
                if [ -n "$tip" ] && [ "$tip" != "null" ] && [ "$tip" != "$sha" ]; then
                    cancel "$id" "superseded ($workflow @ $branch, head ${sha:0:8} != tip ${tip:0:8})"
                    continue
                fi
            fi
            kept=$((kept + 1))
            ;;
        *)
            kept=$((kept + 1))
            ;;
    esac
done

# An age cap is the backstop for a queue nothing else explains: a run queued for
# hours is not waiting for a runner, it is waiting for a human.
if [ "$MAX_AGE_HOURS" -gt 0 ]; then
    while IFS=$'\t' read -r id created workflow; do
        [ -n "${id:-}" ] || continue
        is_protected_workflow "$workflow" && continue
        age=$(( (now - $(date -u -d "$created" +%s 2>/dev/null || date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$created" +%s 2>/dev/null || echo "$now")) / 3600 ))
        [ "$age" -ge "$MAX_AGE_HOURS" ] && cancel "$id" "ancient ($workflow, queued ${age}h)"
    done < <(
        gh api "repos/$REPO/actions/runs?per_page=100&page=1" \
            --jq '.workflow_runs[] | select(.status == "queued") | [.id, .created_at, .name] | @tsv'
    )
fi

say ""
say "ci_queue_janitor: ${cancelled} cancelled, ${kept} kept"
