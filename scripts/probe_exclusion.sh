#!/usr/bin/env bash
# probe_exclusion.sh — turn one declared mutation exclusion into a measurement.
#
# The gate adapter (`scripts/mutation_gate.sh`) declares an `EXCLUDES=( ... )`
# list: files it claims cannot run inside a sweep at all. An unmeasured claim is
# how a dead `lib/src/generation/**` glob survived while the suite still asserted
# it was declared. This script tests the claim for ONE file and writes the result
# down, whichever way it goes:
#
#   promotable   the sweep finished with zero survivors -> the file leaves
#                EXCLUDES and joins the owning manifest, exactly like a ratchet
#                promotion
#   excluded     the sweep finished with survivors -> the exclusion stands, and
#                now carries mutant / survivor counts
#   timeout      the sweep hit the wall-clock cap -> the exclusion is now
#                evidence ("it does not finish"), not an opinion
#   no-report    mutation_test produced nothing (a harness failure) -> recorded
#                so the next probe knows it was inconclusive
#
# Every outcome is appended to `zorphy/mutation-exclusion-probes.txt`, and the
# remaining `unprobed` count is written into `mutationUnprobedBudget` in
# `zorphy/test/release/mutation_scope_inventory_test.dart` — a budget that only
# shrinks, so an exclusion cannot be added without a probe behind it.
#
# Usage:
#   scripts/probe_exclusion.sh <repo-relative path> [--timeout <secs>] [--dry-run]
#
# Example:
#   scripts/probe_exclusion.sh zorphy/lib/src/emission/lens_emitter.dart
#
# Exit codes: 0 = a measurement was recorded (any verdict), 2 = usage/config
# error, 3 = the path is not a declared exclusion.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"
cd "$REPO_ROOT"

ADAPTER="scripts/mutation_gate.sh"
PROBES="zorphy/mutation-exclusion-probes.txt"
INVENTORY_TEST="zorphy/test/release/mutation_scope_inventory_test.dart"
PROBE_TIMEOUT=3600
DRY_RUN=0
PATH_ARG=""

while [ $# -gt 0 ]; do
    case "$1" in
        --timeout) PROBE_TIMEOUT="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        -h|--help) sed -n '2,40p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        -*) echo "probe_exclusion: unknown flag: $1" >&2; exit 2 ;;
        *) PATH_ARG="$1"; shift ;;
    esac
done

[ -n "$PATH_ARG" ] || { echo "usage: $0 <repo-relative path> [--timeout <secs>] [--dry-run]" >&2; exit 2; }
[ -f "$ADAPTER" ] || { echo "probe_exclusion: no adapter at $ADAPTER" >&2; exit 2; }

# The package that owns the file, the manifest that must eventually grade it, and
# the entry spelling each manifest uses (`lib/...` for a local manifest,
# `../zorphy_annotation/...` from zorphy's).
case "$PATH_ARG" in
    zorphy_migrator/lib/*) PKG=zorphy_migrator; MANIFEST="zorphy_migrator/mutation-scope.xml"
                           ENTRY="lib/${PATH_ARG#zorphy_migrator/lib/}" ;;
    zorphy/lib/*)          PKG=zorphy; MANIFEST="zorphy/mutation-scope.xml"
                           ENTRY="lib/${PATH_ARG#zorphy/lib/}" ;;
    zorphy_annotation/lib/*) PKG=zorphy; MANIFEST="zorphy/mutation-scope.xml"
                           ENTRY="../$PATH_ARG" ;;
    *) echo "probe_exclusion: $PATH_ARG is not a package source under zorphy*, so it has no manifest" >&2; exit 2 ;;
esac

is_declared_exclusion() {
    python3 - "$ADAPTER" "$PATH_ARG" <<'PY'
import re, sys
adapter, path = sys.argv[1], sys.argv[2]
source = open(adapter).read()
block = re.search(r'EXCLUDES=\((.*?)\n\)', source, re.S)
declared = set(re.findall(r"'([^']+)'", block.group(1))) if block else set()
sys.exit(0 if path in declared else 1)
PY
}

if ! is_declared_exclusion; then
    echo "probe_exclusion: $PATH_ARG is not in $ADAPTER's EXCLUDES — nothing to probe" >&2
    exit 3
fi

WORK="$(mktemp -d)"
SWEEP_PID=""
SWEEP_STARTED=0
# The normal path restores (and records the verdict) below; this handler covers
# the interrupted one: a TERM must stop the sweep, WAIT for it, and put the
# probed file back before the script dies.
cleanup() {
    local status=$?
    if [ -n "$SWEEP_PID" ] && kill -0 "$SWEEP_PID" 2>/dev/null; then
        kill -TERM -- "-$SWEEP_PID" 2>/dev/null || kill -TERM "$SWEEP_PID" 2>/dev/null || true
        wait "$SWEEP_PID" 2>/dev/null || true
        if [ "$status" -eq 0 ]; then status=143; fi
    fi
    SWEEP_PID=""
    if [ "$SWEEP_STARTED" -eq 1 ]; then
        bash "$HERE/mutation_tree_guard.sh" --restore "$PATH_ARG" >&2 \
            || echo "probe_exclusion: $PATH_ARG could not be restored on exit" >&2
    fi
    rm -rf "$WORK"
    exit "$status"
}
trap cleanup EXIT

write_probe_manifest() {
    python3 - "$MANIFEST" "$ENTRY" "$WORK/probe.xml" <<'PY'
import re, sys
manifest, entry, out = sys.argv[1], sys.argv[2], sys.argv[3]
source = open(manifest).read()
commands = re.search(r'<commands>.*?</commands>', source, re.S).group(0)
with open(out, 'w') as handle:
    handle.write('<?xml version="1.0" encoding="UTF-8"?>\n')
    handle.write('<mutations version="1.2">\n  <files>\n')
    handle.write(f'    <file>{entry}</file>\n')
    handle.write('  </files>\n  ')
    handle.write(commands)
    handle.write('\n</mutations>\n')
PY
}

write_probe_manifest
echo "probe_exclusion: $PATH_ARG measured with $PKG's own test command, cap ${PROBE_TIMEOUT}s"
cat "$WORK/probe.xml"

if [ "$DRY_RUN" -eq 1 ]; then
    echo "probe_exclusion: --dry-run — sweep not started"
    exit 0
fi

# Refuse BEFORE the sweep, never after it: the restore below is unconditional, so
# it can only ever undo the probe's own mutant if the probed file was committed
# when the probe started. This is the one driver that used to skip the check, and
# the guard's own failure text says why it cannot substitute for it — nothing
# there can tell an author's uncommitted edit from a survivor.
CHECK_STATUS=0
bash "$HERE/mutation_tree_guard.sh" --check "$PATH_ARG" || CHECK_STATUS=$?
if [ "$CHECK_STATUS" -ne 0 ]; then
    echo "probe_exclusion: $PATH_ARG is already modified — commit or stash it before probing" >&2
    exit 2
fi

RC=0
START=$SECONDS
# Backgrounded under monitor mode: the child leads its own process group, so
# the handler above stops the whole sweep (timeout + mutation_test) with one
# TERM, and `wait` proves it is gone before the restore.
set -m
if command -v timeout >/dev/null 2>&1; then
    ( cd "$PKG" && rm -rf mutation-out && exec timeout "$PROBE_TIMEOUT" \
        dart run mutation_test "$WORK/probe.xml" -f all -o mutation-out ) >/dev/null 2>&1 &
else
    ( cd "$PKG" && rm -rf mutation-out && \
        exec dart run mutation_test "$WORK/probe.xml" -f all -o mutation-out ) >/dev/null 2>&1 &
fi
SWEEP_PID=$!
set +m
SWEEP_STARTED=1
wait "$SWEEP_PID" || RC=$?
SWEEP_PID=""
WALL=$((SECONDS - START))

# mutation_test restores the file it mutated, but an interrupted sweep leaves the
# mutant in the tree — and a completed one leaves its LAST mutant behind
# (zorphy#820). Restore unconditionally, through the one guard that owns the
# invariant, before anything else touches the file. Under `set -e` a failing
# restore would abort HERE, before the measurement was written down, so its
# status is carried past the report and reported on the way out instead.
RESTORE_STATUS=0
bash "$HERE/mutation_tree_guard.sh" --restore "$PATH_ARG" || RESTORE_STATUS=$?

VERDICT="$(python3 - "$PKG/mutation-out" "$RC" "$WALL" "$PROBES" "$PATH_ARG" <<'PY'
import glob, os, re, sys

outdir, rc, wall, probes, path = sys.argv[1], int(sys.argv[2]), sys.argv[3], sys.argv[4], sys.argv[5]
mutants = survivors = None
for candidate in glob.glob(os.path.join(outdir, '*.md')) + glob.glob(os.path.join(outdir, '*.xml')):
    text = open(candidate, errors='ignore').read()
    hit = re.search(r'\|\s*Mutations\s*\|\s*(\d+)', text) or re.search(r'mutations="(\d+)"', text)
    if hit and mutants is None:
        mutants = int(hit.group(1))
    hit = re.search(r'\|\s*Undetected\s*\|\s*(\d+)', text)
    if hit and survivors is None:
        survivors = int(hit.group(1))

if rc == 124:
    status, detail = 'timeout', f'still running at {wall}s — the exclusion, measured'
elif mutants is None:
    status, detail = 'no-report', f'no report written (rc={rc}, {wall}s) — inconclusive'
elif survivors == 0:
    status, detail = 'promotable', f'{mutants} mutants, 0 survived, {wall}s'
else:
    status, detail = 'excluded', f'{mutants} mutants, {survivors} survived, {wall}s'

rows = []
if os.path.exists(probes):
    rows = [l for l in open(probes).read().splitlines()
            if l.strip() and not l.startswith('#') and not l.startswith(path + '\t')]
rows.append(f'{path}\t{status}\t{detail}')
with open(probes, 'w') as handle:
    handle.write('# Mutation exclusion probes — one measured line per file the adapter\n')
    handle.write('# declares in `EXCLUDES` (scripts/mutation_gate.sh). Written by\n')
    handle.write('# `scripts/probe_exclusion.sh`; never hand-edited.\n')
    handle.write('#\n')
    handle.write('# promotable  -> the file sweeps clean; it belongs in the manifest\n')
    handle.write('# excluded    -> survivors; the exclusion stands, with counts\n')
    handle.write('# timeout     -> it does not finish inside a sweep: the real reason\n')
    handle.write('# no-report   -> the probe was inconclusive; probe it again\n')
    for row in sorted(rows):
        handle.write(row + '\n')
print(status + '\t' + detail)
PY
)"

STATUS="${VERDICT%%$'\t'*}"
DETAIL="${VERDICT#*$'\t'}"
echo "probe_exclusion: $PATH_ARG -> $STATUS ($DETAIL)"

if [ "$RESTORE_STATUS" -ne 0 ]; then
    echo "probe_exclusion: the sweep ran but $PATH_ARG could not be restored — the verdict above is recorded, the tree is NOT clean" >&2
    exit "$RESTORE_STATUS"
fi

if [ "$STATUS" = "promotable" ]; then
    python3 - "$PATH_ARG" "$ENTRY" "$MANIFEST" "$ADAPTER" <<'PY'
import re, sys
path, entry, manifest, adapter = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]

source = open(manifest).read()
files_open = source.index('<files>') + len('<files>')
files_close = source.index('</files>')
files = source[files_open:files_close]
if f'<file>{entry}</file>' not in files:
    added = files.rstrip('\n') + f'\n    <file>{entry}</file>\n  '
    source = source[:files_open] + added + source[files_close:]
    open(manifest, 'w').write(source)

adapter_source = open(adapter).read()
adapter_source = re.sub(r"[ \t]*'" + re.escape(path) + r"'\n", '', adapter_source)
open(adapter, 'w').write(adapter_source)
PY
    echo "probe_exclusion: promoted into $MANIFEST and removed from EXCLUDES — commit both files together"
fi

UNPROBED="$(grep -c $'\tunprobed\t' "$PROBES" 2>/dev/null || true)"
UNPROBED="${UNPROBED:-0}"
python3 - "$INVENTORY_TEST" "$UNPROBED" <<'PY'
import re, sys
test, unprobed = sys.argv[1], sys.argv[2]
source = open(test).read()
updated = re.sub(r'const int mutationUnprobedBudget = \d+;',
                 f'const int mutationUnprobedBudget = {unprobed};', source, count=1)
if updated != source:
    open(test, 'w').write(updated)
print(f'probe_exclusion: {unprobed} exclusion(s) still unprobed')
PY
