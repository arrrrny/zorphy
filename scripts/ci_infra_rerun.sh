#!/usr/bin/env bash
# ci_infra_rerun.sh — re-run the CI jobs a runner killed, and nothing else.
#
# A shard that spends three hours grading 143 mutants is exposed to the runner
# pool recycling underneath it. When that happens the job dies with
#
#   ##[error]The runner has received a shutdown signal. ...
#   ##[error]Process completed with exit code 143.
#
# and produces **no verdict**: the sweep never reached its gate step, the report
# was never written, and the PR inherits a red shard that says nothing about its
# mutants. zorphy hit exactly that three times in one day — #857 shard 3 at 76 %
# progress, #850 and #828 shard 4 at 83 % — and `gh run rerun --job` is the only
# thing that answers it.
#
# That is a human doing the fleet's bookkeeping, so this script does it: find the
# failed jobs whose log ends in an infrastructure kill and re-run those. The line
# it will not cross is the one that matters — a survivor is a finding, and a
# finding is never re-rolled until it passes:
#
#   * the signal must be an infrastructure one (`shutdown signal`, exit 143 for
#     SIGTERM, exit 137 for SIGKILL/OOM). An ordinary failing exit is left alone.
#   * a log that carries a mutation verdict is skipped even alongside the signal,
#     so a shard that reported survivors before dying keeps its red.
#   * a run already at `--max-attempts` is skipped: an infrastructure fail that
#     repeats three times is a finding about the job's length, not about luck.
#   * only a COMPLETE run is re-runnable (`gh` refuses otherwise), so a run whose
#     other shards are still sweeping is reported and left for the next pass.
#
# Exit codes: 0 success (including "nothing to re-run"), 2 usage/config error,
# a run list, job list or job log that could not be read, or a re-run `gh`
# refused (a broken or rate-limited `gh` must not read as "nothing to heal" —
# a 403'd log carries no marker, so silence looked exactly like a real red).
#
# Usage:
#   bash scripts/ci_infra_rerun.sh --repo owner/name [--since-hours N]
#                                  [--max N] [--max-attempts N] [--dry-run]
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-}"
SINCE_HOURS=24
MAX_RERUNS=3
MAX_ATTEMPTS=3
DRY_RUN=false

usage() {
    printf '%s\n' \
        'usage: ci_infra_rerun.sh --repo <owner/name> [--since-hours N]' \
        '                         [--max N] [--max-attempts N] [--dry-run]' >&2
}

while [ $# -gt 0 ]; do
    case "$1" in
        --repo|--since-hours|--max|--max-attempts)
            if [ $# -lt 2 ]; then
                echo "ci_infra_rerun: $1 needs a value" >&2
                usage
                exit 2
            fi
            case "$1" in
                --repo) REPO="$2" ;;
                --since-hours) SINCE_HOURS="$2" ;;
                --max) MAX_RERUNS="$2" ;;
                --max-attempts) MAX_ATTEMPTS="$2" ;;
            esac
            shift 2 ;;
        --dry-run) DRY_RUN=true; shift ;;
        *) echo "ci_infra_rerun: unknown argument: $1" >&2; usage; exit 2 ;;
    esac
done

if [ -z "$REPO" ]; then
    echo "ci_infra_rerun: --repo is required (or set GITHUB_REPOSITORY)" >&2
    usage
    exit 2
fi
case "$REPO" in
    */*) ;;
    *) echo "ci_infra_rerun: --repo must be <owner>/<name>, got: $REPO" >&2; exit 2 ;;
esac
for value in "$SINCE_HOURS" "$MAX_RERUNS" "$MAX_ATTEMPTS"; do
    case "$value" in
        ''|*[!0-9]*)
            echo "ci_infra_rerun: --since-hours/--max/--max-attempts must be integers" >&2
            exit 2 ;;
    esac
done
# They are digits, but Bash reads a leading zero as octal: --since-hours 08
# would die "value too great for base" and 010 would silently mean eight
# hours. Normalize once, after the validation above.
SINCE_HOURS=$((10#$SINCE_HOURS))
MAX_RERUNS=$((10#$MAX_RERUNS))
MAX_ATTEMPTS=$((10#$MAX_ATTEMPTS))

# The markers of an infrastructure kill, and the markers of a real verdict. Both
# are matched against the job log's TAIL: the kill message is the last thing a
# runner writes.
#
# `received a shutdown signal` is the primary marker and the only one that is
# unambiguous. Exit 143 (SIGTERM) and 137 (SIGKILL) also end a job whose
# `timeout-minutes` cap fired, and re-running THAT just spends the same hours
# again — so a bare exit code only counts when the log does not report a cap.
INFRA_MARKERS='received a shutdown signal'
INFRA_WEAK_MARKERS='Process completed with exit code 143|Process completed with exit code 137'
CAP_MARKERS='exceeded the maximum execution time|The job running on runner .* has exceeded'
VERDICT_MARKERS='Undetected Mutations: [1-9]|mutations were not detected|FAIL —'

gh_json() { gh "$@" --repo "$REPO"; }

# Every failed, cancelled or unfinished run created inside the window, newest
# first.
#
# `cancelled` is inspected alongside `failure`: a runner kill does not always
# conclude `failure` (a lost runner ends `cancelled`, and dozens of shard jobs
# here are), so a shutdown hidden behind that conclusion would be invisible.
# Widening is safe because the log markers below are the real gate: an ordinary
# or superseded cancellation ends with "The operation was canceled." and no
# infrastructure marker, so it is still rejected.
#
# `null` is inspected because a run reports no conclusion until every job
# settles, and a shard that died while a sibling was still sweeping leaves
# exactly that shape: the dead job is real, the run is still `in_progress`, and
# a census that skips it never revisits the shard. `gh` exports that unfinished
# conclusion as an empty string (older shapes as `null`), so both are selected.
# Those runs are counted and deferred by the `run_status` check below, which is
# where "only a complete run can be re-run" belongs — not in the census.
#
# `--created` is asked of the SERVER, not filtered here: the fleet produces more
# than a hundred runs a day, so a plain `--limit` list returns only the last few
# hours and a slower failure (a two-hour shard that died this morning) falls out
# of the page and is silently never re-run. The limit then bounds the answer
# inside the window rather than the window itself.
since_iso="$(date -u -v-"${SINCE_HOURS}"H +%Y-%m-%dT%H:%M:%SZ 2>/dev/null \
    || date -u -d "-${SINCE_HOURS} hours" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || echo '')"
list_args=(run list --limit 200
    --json databaseId,status,conclusion,workflowName,headBranch,createdAt,attempt
    --jq '(length | "fetched\t" + tostring),
          (.[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == null or .conclusion == "") | [.databaseId, .status, .workflowName, .headBranch, .attempt, .createdAt] | @tsv)')
if [ -n "$since_iso" ]; then
    list_args+=(--created ">=$since_iso")
fi
if ! runs="$(gh_json "${list_args[@]}")"; then
    echo "ci_infra_rerun: gh run list failed" >&2
    exit 2
fi
# The --limit warning is about FETCHED runs, not failures: 199 successes and
# one failure still means older failures may have fallen off the page. The
# first line carries that count; the census rows follow it.
fetched_runs="$(printf '%s\n' "$runs" | head -n 1 | cut -f 2)"
runs="$(printf '%s\n' "$runs" | tail -n +2)"
if [ "${fetched_runs:-0}" -ge 200 ]; then
    echo "ci_infra_rerun: warning: the run list hit --limit 200; older failures inside the window may be missing" >&2
fi
if [ -z "$runs" ]; then
    echo "ci_infra_rerun: no failed runs to inspect"
    exit 0
fi

cutoff_epoch=$(( $(date -u +%s) - SINCE_HOURS * 3600 ))
inspected=0
rerun=0
skipped_verdict=0
skipped_attempts=0
skipped_incomplete=0
skipped_max=0
unreadable=0
no_log=0
rate_limited=0
refused=0

while IFS=$'\t' read -r run_id run_status workflow branch attempt created; do
    [ -z "$run_id" ] && continue
    created_epoch="$(date -u -j -f '%Y-%m-%dT%H:%M:%SZ' "$created" +%s 2>/dev/null \
        || date -u -d "$created" +%s 2>/dev/null || echo 0)"
    if [ "$created_epoch" -ne 0 ] && [ "$created_epoch" -lt "$cutoff_epoch" ]; then
        continue
    fi
    inspected=$(( inspected + 1 ))

    if ! jobs="$(gh_json run view "$run_id" \
        --json jobs \
        --jq '.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled") | [.databaseId, .name] | @tsv' \
        2>&1)"; then
        echo "ci_infra_rerun: could not read the job list for run $run_id: $jobs" >&2
        unreadable=$(( unreadable + 1 ))
        continue
    fi
    [ -z "$jobs" ] && continue

    while IFS=$'\t' read -r job_id job_name; do
        [ -z "$job_id" ] && continue
        if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then
            echo "ci_infra_rerun: skip $workflow / $job_name on $branch — attempt $attempt already at --max-attempts $MAX_ATTEMPTS"
            skipped_attempts=$(( skipped_attempts + 1 ))
            continue
        fi
        if [ "$run_status" != "completed" ]; then
            echo "ci_infra_rerun: defer $workflow / $job_name on $branch — run $run_id is $run_status, and only a complete run can be re-run"
            skipped_incomplete=$(( skipped_incomplete + 1 ))
            continue
        fi

        # A log that cannot be read is NOT a log without an infrastructure
        # marker: a rate-limited or 403'd `gh` answered nothing, and treating
        # that as "this red is real" silently skips the exact runs the pass
        # exists to heal (a 126-run pass answered 0 re-runs that way). The read
        # fails the step, like the run list above.
        if ! log_raw="$(gh api "repos/$REPO/actions/jobs/$job_id/logs" 2>&1)"; then
            if printf '%s' "$log_raw" | grep -q 'rate limit\|HTTP 403'; then
                echo "ci_infra_rerun: gh is rate-limited; no attempt was made on $workflow / $job_name on $branch" >&2
                rate_limited=$(( rate_limited + 1 ))
                continue
            fi
            # A log that no longer exists is not a log this pass failed to read.
            # GitHub drops a job's log blob once it expires, and a cancelled job
            # never writes one at all, so `BlobNotFound` is a fact about
            # retention rather than about the red: it cannot be judged today and
            # no re-run would change that. Counting it as unreadable made the
            # janitor red by construction — the 17:31 pass hit 1,254 of them and
            # exited 2 (run 48605180365), so the one job that heals CIs was
            # itself a permanent red. Counted, summarised once, and not fatal;
            # every OTHER read failure still fails the pass.
            if printf '%s' "$log_raw" | grep -q 'BlobNotFound'; then
                no_log=$(( no_log + 1 ))
                continue
            fi
            echo "ci_infra_rerun: could not read the log for $workflow / $job_name on $branch: $log_raw" >&2
            unreadable=$(( unreadable + 1 ))
            continue
        fi
        full_text="$(printf '%s' "$log_raw" | sed 's/\x1b\[[0-9;]*m//g')"
        tail_text="$(printf '%s' "$full_text" | tail -c 20000)"
        if printf '%s' "$tail_text" | grep -Eq "$INFRA_MARKERS"; then
            signal="$(printf '%s' "$tail_text" | grep -Eo "$INFRA_MARKERS" | tail -1)"
        elif printf '%s' "$tail_text" | grep -Eq "$INFRA_WEAK_MARKERS" \
            && ! printf '%s' "$tail_text" | grep -Eq "$CAP_MARKERS"; then
            signal="$(printf '%s' "$tail_text" | grep -Eo "$INFRA_WEAK_MARKERS" | tail -1)"
        else
            continue
        fi
        if printf '%s' "$full_text" | grep -Eq "$VERDICT_MARKERS"; then
            echo "ci_infra_rerun: skip $workflow / $job_name on $branch — the log carries a mutation verdict, which a re-run would re-roll rather than answer"
            skipped_verdict=$(( skipped_verdict + 1 ))
            continue
        fi
        if [ "$rerun" -ge "$MAX_RERUNS" ]; then
            echo "ci_infra_rerun: skip $workflow / $job_name on $branch — --max $MAX_RERUNS reached this pass"
            skipped_max=$(( skipped_max + 1 ))
            continue
        fi

        if [ "$DRY_RUN" = "true" ]; then
            echo "ci_infra_rerun: would re-run $workflow / $job_name on $branch (attempt $attempt) — $signal"
        else
            if gh run rerun --job "$job_id" --repo "$REPO" >/dev/null 2>&1; then
                echo "ci_infra_rerun: re-ran $workflow / $job_name on $branch (attempt $attempt) — $signal"
            else
                echo "ci_infra_rerun: could not re-run $workflow / $job_name on $branch — gh refused" >&2
                refused=$(( refused + 1 ))
                continue
            fi
        fi
        rerun=$(( rerun + 1 ))
    done <<< "$jobs"
done <<< "$runs"

echo "ci_infra_rerun: inspected $inspected failed run(s); $rerun re-run(s), $skipped_verdict verdict(s) left red, $skipped_attempts at the attempt cap, $skipped_max at the --max cap, $skipped_incomplete waiting on a run to finish, $no_log with no log left to read"
if [ "$rate_limited" -gt 0 ]; then
    echo "ci_infra_rerun: $rate_limited job log(s) unreadable — gh is rate-limited, so those reds were NOT judged; re-run this pass when the limit resets" >&2
    exit 2
fi
if [ "$unreadable" -gt 0 ]; then
    echo "ci_infra_rerun: $unreadable job log(s) could not be read, so those reds were NOT judged" >&2
    exit 2
fi
if [ "$refused" -gt 0 ]; then
    echo "ci_infra_rerun: $refused re-run(s) were refused by gh, so those reds were NOT re-run" >&2
    exit 2
fi
exit 0
