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
# Exit codes: 0 launched (the status document exists), 1 the launch failed,
# 2 usage or engine resolution error.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CI_VERSION="${ZURAFFA_CI_VERSION:-^1.0.0}"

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
# reads); an explicit --budget wins.
if [ -z "$BUDGET" ]; then
    BUDGET=5400
    declared="$(grep -m1 -E '^# *gate-timeout: *[0-9]+' "$GATE" 2>/dev/null || true)"
    declared="${declared##*[!0-9]}"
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
    engine=(dart run "$PACKAGE_DIR/bin/zci.dart")
    help_text="$("${engine[@]}" run --help 2>&1 || true)"
    case "$help_text" in
        *--status*) ;;
        *) die "the zuraffa_ci at $PACKAGE_DIR has no 'zci run --status' (need >= 1.4.0)" ;;
    esac
else
    command -v dart >/dev/null 2>&1 || die "dart is required"
    engine=(dart pub global run zuraffa_ci:zci)
    help_text="$("${engine[@]}" run --help 2>&1 || true)"
    case "$help_text" in
        *--status*) ;;
        *)
            echo "gate_detached: activating zuraffa_ci $CI_VERSION (no 'zci run --status' installed)" >&2
            dart pub global activate zuraffa_ci "$CI_VERSION" >&2
            help_text="$("${engine[@]}" run --help 2>&1 || true)"
            case "$help_text" in
                *--status*) ;;
                *) die "zuraffa_ci still has no 'zci run --status' after activation (need >= 1.4.0)" ;;
            esac ;;
    esac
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
    if command -v setsid >/dev/null 2>&1; then printf 'setsid '; fi
    printf '%q ' "${run_cmd[@]}"
    printf '\npoll:   '
    printf '%q ' "${poll_cmd[@]}"
    printf '\n'
    exit 0
fi

# No stale document may pass for a fresh launch.
rm -f "$STATUS"

# setsid puts the gate in its own session and process group, so a TERM sent to
# the caller's group (the agent step cap) cannot reach it. Without setsid the
# best available detach is nohup + closed stdio.
if command -v setsid >/dev/null 2>&1; then
    setsid nohup "${run_cmd[@]}" </dev/null >/dev/null 2>&1 &
else
    nohup "${run_cmd[@]}" </dev/null >/dev/null 2>&1 &
fi

# zci writes the status document as it starts: its presence is the launch
# receipt (and carries the gate pid), not the launcher's own child pid.
waited=0
while [ ! -s "$STATUS" ]; do
    if [ "$waited" -ge "$START_TIMEOUT" ]; then
        echo "gate_detached: no status document at $STATUS after ${START_TIMEOUT}s - the launch failed" >&2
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

pid="$(sed -n 's/.*"pid":\([0-9][0-9]*\).*/\1/p' "$STATUS" | head -n 1)"
echo "gate detached${pid:+ (pid $pid)}"
printf '  gate:   '
printf '%q ' "${gate_cmd[@]}"
printf '\n  status: %s\n  log:    %s\n  budget: %ss\n' "$STATUS" "$LOG" "$BUDGET"
printf '  poll:   '
printf '%q ' "${poll_cmd[@]}"
printf '\n  follow: tail -n +1 -f %q\n' "$LOG"
