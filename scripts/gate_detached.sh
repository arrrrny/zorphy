#!/usr/bin/env bash
# gate_detached.sh - launch the merge gate detached from the agent step cap.
#
# Why (issue #1279): the merge gate (`./scripts/local_ci.sh`) runs for hours,
# but an agent's shell tool call is capped (120s on the shared hosts). A gate
# wrapped in ONE bounded tool call is killed at that cap (exit 143, TERM)
# while the gate itself is healthy and its own budget is 10800s. The cap
# belongs to the agent harness, not this repository, so the durable in-repo
# rule is to never run the gate inside the calling shell: launch it in its own
# session, publish the live run as a `zci` status document, and poll that
# document with `zci status --status-file`.
#
# Usage:
#   scripts/gate_detached.sh [options] [--] [local_ci args...]
#
# Options:
#   --status <path>          status document (default: $TMPDIR/zorphy-gate-<stamp>.json)
#   --log <path>             gate log (default: next to the status document)
#   --budget <seconds>       hard ceiling for the gate
#                            (default: the `# gate-timeout:` header of
#                            scripts/local_ci.sh, else 5400)
#   --heartbeat-seconds <n>  silence before zci writes a heartbeat (default 15)
#   --start-timeout <n>      seconds to wait for the status document (default 10)
#   --dry-run                print the detached command, launch nothing
#   -h, --help               this text
#
# The gate is `./scripts/local_ci.sh` run from the monorepo root; every
# argument after `--` is passed through to it (e.g. `--job test`). The launcher
# returns as soon as the status document exists; the gate keeps running in its
# own session, so the caller's step cap can no longer kill it.
#
# The gate must run in its own session: `setsid` is used when present, with a
# `python3` setsid fallback, and the launch is refused when neither exists
# (`nohup` alone only ignores SIGHUP, not the caller group's TERM).
#
# Engine preparation (the `run --help` probe, `dart pub global activate`)
# happens inside the caller's step cap, so it is bounded by
# GATE_DETACHED_PREP_TIMEOUT (default 60s): on a timeout the launcher says what
# to finish separately instead of hanging.
#
# Exit codes: 0 launched (the status document exists), 1 the launch failed,
# 2 usage or engine resolution error.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.0.0}"
PREP_TIMEOUT="${GATE_DETACHED_PREP_TIMEOUT:-60}"

STATUS=""
LOG=""
BUDGET=""
HEARTBEAT=15
START_TIMEOUT=10
DRY_RUN=0
GATE_ARGS=()

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"
}

die() { echo "gate_detached: $*" >&2; exit 2; }

# Engine preparation runs synchronously, before anything is detached: bound
# it so a stalled dart/pub cannot hit the caller's step cap and kill the
# launcher before it has launched anything - the exact failure #1279 is about.
bounded() {
    if command -v timeout >/dev/null 2>&1; then
        timeout "$PREP_TIMEOUT" "$@"
    else
        "$@"
    fi
}

# `zci run --help` for the resolved engine, bounded. A timeout is a
# resolution error that names the setup to finish separately.
engine_help() {
    local out rc
    out="$(bounded "${engine[@]}" run --help 2>&1)" && rc=0 || rc=$?
    if [ "$rc" -eq 124 ]; then
        die "engine preparation timed out after ${PREP_TIMEOUT}s (${engine[*]} run --help); finish the zuraffa_ci setup separately (dart pub global activate zuraffa_ci $CI_VERSION), then relaunch"
    fi
    printf '%s' "$out"
}

while [ $# -gt 0 ]; do
    case "$1" in
        --status)
            [ $# -ge 2 ] || die "--status needs a value"
            STATUS="$2"; shift 2 ;;
        --status=*) STATUS="${1#*=}"; shift ;;
        --log)
            [ $# -ge 2 ] || die "--log needs a value"
            LOG="$2"; shift 2 ;;
        --log=*) LOG="${1#*=}"; shift ;;
        --budget)
            [ $# -ge 2 ] || die "--budget needs a value"
            BUDGET="$2"; shift 2 ;;
        --budget=*) BUDGET="${1#*=}"; shift ;;
        --heartbeat-seconds)
            [ $# -ge 2 ] || die "--heartbeat-seconds needs a value"
            HEARTBEAT="$2"; shift 2 ;;
        --heartbeat-seconds=*) HEARTBEAT="${1#*=}"; shift ;;
        --start-timeout)
            [ $# -ge 2 ] || die "--start-timeout needs a value"
            START_TIMEOUT="$2"; shift 2 ;;
        --start-timeout=*) START_TIMEOUT="${1#*=}"; shift ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) usage; exit 0 ;;
        --) shift; GATE_ARGS=("$@"); break ;;
        -*) die "unknown option: $1 (gate flags go after --)" ;;
        *) GATE_ARGS=("$@"); break ;;
    esac
done

for pair in "heartbeat-seconds:$HEARTBEAT" "start-timeout:$START_TIMEOUT"; do
    name="${pair%%:*}"; value="${pair#*:}"
    case "$value" in
        ''|*[!0-9]*) die "--$name must be a positive integer (got: '$value')" ;;
    esac
    [ "$value" -gt 0 ] || die "--$name must be a positive integer (got: '$value')"
done

GATE="$ROOT_DIR/scripts/local_ci.sh"
[ -f "$GATE" ] || die "no gate at $GATE"

# The gate's declared ceiling is a repo property (the same header gate-run.sh
# reads); an explicit --budget wins. Read the digits right after the colon:
# the line may carry trailing whitespace or a comment (`# gate-timeout: 10800
# # 3 hours`) and still declare 10800.
if [ -z "$BUDGET" ]; then
    BUDGET=5400
    declared="$(sed -n 's/^# *gate-timeout: *\([0-9][0-9]*\).*/\1/p' "$GATE" 2>/dev/null | head -n 1 || true)"
    if [ -n "$declared" ]; then BUDGET="$declared"; fi
fi
case "$BUDGET" in
    ''|*[!0-9]*) die "--budget must be a positive integer (got: '$BUDGET')" ;;
esac
[ "$BUDGET" -gt 0 ] || die "--budget must be a positive integer (got: '$BUDGET')"

if [ -z "$STATUS" ] || [ -z "$LOG" ]; then
    stamp="$(date +%Y%m%dT%H%M%S)-$$"
    [ -n "$STATUS" ] || STATUS="${TMPDIR:-/tmp}/zorphy-gate-$stamp.json"
    [ -n "$LOG" ] || LOG="${TMPDIR:-/tmp}/zorphy-gate-$stamp.log"
fi
mkdir -p "$(dirname "$STATUS")" "$(dirname "$LOG")" 2>/dev/null || true
[ ! -d "$STATUS" ] || die "status path is a directory: $STATUS"

# The engine comes from the same places local_ci.sh reads, in the same order:
# an explicit $ZURAFFA_CI_PACKAGE, the sibling checkout, then the published
# package. The status document needs `zci run --status` / `zci status`.
engine=()
PACKAGE_DIR=""
if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
    PACKAGE_DIR="$ZURAFFA_CI_PACKAGE"
elif [ -f "$ROOT_DIR/../zuraffa_ci/pubspec.yaml" ]; then
    PACKAGE_DIR="$ROOT_DIR/../zuraffa_ci"
fi
if [ -n "$PACKAGE_DIR" ]; then
    [ -f "$PACKAGE_DIR/pubspec.yaml" ] || die "no zuraffa_ci at $PACKAGE_DIR"
    PACKAGE_DIR="$(cd "$PACKAGE_DIR" && pwd)"
    [ -f "$PACKAGE_DIR/bin/zci.dart" ] || die "no bin/zci.dart in $PACKAGE_DIR"
    if [ -n "${ZURAFFA_CI_PACKAGE:-}" ]; then
        # local_ci.sh runs from the repo root: a checkout named relative to a
        # subdirectory must reach it absolute, or it resolves against the
        # wrong directory there and the gate exits 2.
        export ZURAFFA_CI_PACKAGE="$PACKAGE_DIR"
    fi
    engine=(dart run "$PACKAGE_DIR/bin/zci.dart")
    help_text="$(engine_help)"
    case "$help_text" in
        *--status*) ;;
        *) die "the zuraffa_ci at $PACKAGE_DIR has no 'zci run --status' (need >= 1.4.0)" ;;
    esac
else
    command -v dart >/dev/null 2>&1 || die "dart is required"
    engine=(dart pub global run zuraffa_ci:zci)
    help_text="$(engine_help)"
    case "$help_text" in
        *--status*) ;;
        *)
            if [ "$DRY_RUN" -eq 1 ]; then
                echo "gate_detached: dry run: would activate zuraffa_ci $CI_VERSION (no 'zci run --status' installed)" >&2
            else
                echo "gate_detached: activating zuraffa_ci $CI_VERSION (no 'zci run --status' installed)" >&2
                activation_rc=0
                bounded dart pub global activate zuraffa_ci "$CI_VERSION" >&2 || activation_rc=$?
                case "$activation_rc" in
                    0) ;;
                    124) die "activating zuraffa_ci $CI_VERSION timed out after ${PREP_TIMEOUT}s; finish it separately, then relaunch" ;;
                    *) die "zuraffa_ci activation failed for $CI_VERSION (exit $activation_rc)" ;;
                esac
                help_text="$(engine_help)"
                case "$help_text" in
                    *--status*) ;;
                    *) die "zuraffa_ci still has no 'zci run --status' after activation (need >= 1.4.0)" ;;
                esac
            fi ;;
    esac
fi

# The gate must run in its own session, so a TERM sent to the caller's process
# group (the agent step cap) cannot reach it. `nohup` alone is NOT isolation:
# it only ignores SIGHUP.
session=()
if command -v setsid >/dev/null 2>&1; then
    session=(setsid)
elif command -v python3 >/dev/null 2>&1; then
    session=(python3 -c 'import os,sys; os.setsid(); os.execvp(sys.argv[1], sys.argv[1:])')
fi

gate_cmd=(./scripts/local_ci.sh ${GATE_ARGS[@]+"${GATE_ARGS[@]}"})
run_cmd=("${engine[@]}" run --cwd "$ROOT_DIR" --status "$STATUS" --log "$LOG" \
    --heartbeat-seconds "$HEARTBEAT" --max-seconds "$BUDGET" --kill-after 30 \
    -- "${gate_cmd[@]}")
poll_cmd=("${engine[@]}" status --status-file "$STATUS" --json)

if [ "$DRY_RUN" -eq 1 ]; then
    printf 'gate:   '
    printf '%q ' "${gate_cmd[@]}"
    printf '\nstatus: %s\nlog:    %s\nbudget: %ss\n' "$STATUS" "$LOG" "$BUDGET"
    printf 'launch: '
    if [ "${#session[@]}" -gt 0 ]; then printf '%q ' "${session[@]}"; fi
    printf '%q ' "${run_cmd[@]}"
    printf '\npoll:   '
    printf '%q ' "${poll_cmd[@]}"
    printf '\n'
    exit 0
fi

[ "${#session[@]}" -gt 0 ] || die "no setsid (or python3) to start the gate in its own session; install util-linux, or run from a terminal that survives the caller"

# No stale document may pass for a fresh launch, and a live gate's document
# must never be deleted out from under it: two launches sharing an explicit
# --status would otherwise read each other's state.
if [ -s "$STATUS" ]; then
    old_pid="$(sed -n 's/.*"pid":\([0-9][0-9]*\).*/\1/p' "$STATUS" | head -n 1)"
    if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
        die "status document $STATUS belongs to running pid $old_pid"
    fi
fi
rm -f "$STATUS"

# The launch handle: the detached process records its own pid before exec'ing
# the engine, so a startup timeout can terminate it even when `setsid` had to
# fork to become a session leader.
LAUNCH_PID_FILE="$STATUS.launch-pid"
rm -f "$LAUNCH_PID_FILE"
"${session[@]}" nohup bash -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' \
    _ "$LAUNCH_PID_FILE" "${run_cmd[@]}" </dev/null >/dev/null 2>&1 &
launch_job=$!

# A launch the caller was told failed must not keep running: terminate and
# reap it (the engine is its session's leader, so signal the whole group).
cancel_pending_launch() {
    local pid n
    pid="$(cat "$LAUNCH_PID_FILE" 2>/dev/null || true)"
    if [ -z "$pid" ]; then
        # the handle was not written yet: the direct child is all we have
        kill -TERM "$launch_job" 2>/dev/null || true
        wait "$launch_job" 2>/dev/null || true
        return 0
    fi
    if kill -0 "$pid" 2>/dev/null; then
        kill -TERM -- "-$pid" 2>/dev/null || kill -TERM "$pid" 2>/dev/null || true
        n=0
        while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 5 ]; do
            sleep 1
            n=$((n + 1))
        done
        kill -KILL -- "-$pid" 2>/dev/null || kill -KILL "$pid" 2>/dev/null || true
    fi
    rm -f "$LAUNCH_PID_FILE"
    # the direct child cannot outlive the cancel either; it is usually the
    # session parent that already exited, so this reaps at once
    kill -TERM "$launch_job" 2>/dev/null || true
    wait "$launch_job" 2>/dev/null || true
}

# zci writes the status document as it starts: its presence is the launch
# receipt (and carries the gate pid), not the launcher's own child pid.
waited=0
while [ ! -s "$STATUS" ]; do
    if [ "$waited" -ge "$START_TIMEOUT" ]; then
        cancel_pending_launch
        echo "gate_detached: no status document at $STATUS after ${START_TIMEOUT}s - the launch was cancelled" >&2
        if [ -s "$LOG" ]; then
            echo "gate_detached: log tail ($LOG):" >&2
            tail -n 20 "$LOG" >&2
        else
            echo "gate_detached: no log at $LOG either" >&2
        fi
        exit 1
    fi
    sleep 1
    waited=$((waited + 1))
done
rm -f "$LAUNCH_PID_FILE"

pid="$(sed -n 's/.*"pid":\([0-9][0-9]*\).*/\1/p' "$STATUS" | head -n 1)"
echo "gate detached${pid:+ (pid $pid)}"
printf '  gate:   '
printf '%q ' "${gate_cmd[@]}"
printf '\n  status: %s\n  log:    %s\n  budget: %ss\n' "$STATUS" "$LOG" "$BUDGET"
printf '  poll:   '
printf '%q ' "${poll_cmd[@]}"
printf '\n  follow: tail -n +1 -f %q\n' "$LOG"
