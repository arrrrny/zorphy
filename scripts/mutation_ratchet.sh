#!/usr/bin/env bash
# mutation_ratchet.sh — walk the mutation backlog down, a measured batch at a time.
#
# The backlog (`zorphy/mutation-sweep-backlog.txt`) is a to-do list, and this
# script is the thing that works through it without a human watching:
#
#   0. UNSWEPT  a scoped file that `zorphy/mutation-swept.txt` does not name has
#               never been graded — a promotion changes the manifest, not a
#               source, so the push twin grades nothing for it, and a cancelled
#               push run loses it for good (issue #981). Those come FIRST: an
#               ungraded scoped file is a bigger hole than an ungraded backlog
#               entry. Graded clean -> its ledger row lands in this pass's PR.
#   1. CENSUS   `--measure-weights` counts each backlog file's mutants, so the
#               batch is chosen by MASS, not by filename order (a 220-mutant
#               emitter and a 1-mutant enum cost the same to *list*, not to kill).
#   2. PROMOTE  the cheapest files that fit `--budget` move from the registry into
#               the manifest that owns their tree.
#   3. SWEEP    the owning package's test command runs against just those files.
#   4. VERDICT  zero survivors -> keep the promotion and lower the budget in the
#               inventory test, on a branch this script pushes. Survivors -> put
#               every file back and report them, so the next pass knows exactly
#               which assertions are missing.
#
# Nothing is ever "excluded" by this script: a file it cannot promote stays a
# declared to-do. That is the whole difference between a ratchet and a rubber
# stamp.
#
# Usage:
#   scripts/mutation_ratchet.sh [--budget <n>] [--dry-run] [--max-files <n>]
#
#   --budget      mutants allowed in one batch (default 60). The measured cost is
#                 ~50 s per mutant (the ladder runs `dart test` per mutant, and a
#                 survivor pays the analyzer pass too — a probe measured 829 s
#                 for 16 mutants), so 60 mutants is ~50 minutes:
#                 the batch is the atomic unit of review AND it has to fit the
#                 CI job that runs it.
#   --max-files   files allowed in one batch (default 3).
#   --dry-run     print the batch and exit; change nothing.
#   --probe-exclusion <path>
#                 delegate to the shared gate: `zmutation_gate exclusions
#                 --probe <path>` measures ONE file declared in
#                 `zorphy/mutation-exclusions.txt`. The batch walk below never
#                 touches that registry, so this is the only path that turns an
#                 exclusion into evidence (and promotes the file if it sweeps
#                 clean). The probe moved out of this repo when the gate took the
#                 queue over: the registry is a bounded, measured file now.
#
# Exit codes: 0 = nothing to do or a batch landed, 1 = survivors reported,
# 2 = configuration/usage error.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/.." && pwd)"
cd "$REPO_ROOT"

REGISTRY="zorphy/mutation-sweep-backlog.txt"
# The scoped files a sweep has already graded clean. Anything in a manifest but
# not here is this pass's first job — see `mutation_swept_ledger.py` for why a
# promotion cannot rely on the push twin (issue #981, one merge later).
LEDGER="zorphy/mutation-swept.txt"
SCOPES=(zorphy/mutation-scope.xml zorphy_migrator/mutation-scope.xml)
WEIGHTS_TABLES=(zorphy/mutation-weights.txt zorphy_migrator/mutation-weights.txt)
BUDGET=60
MAX_FILES=3
DRY_RUN=0
REPORT="${RATCHET_REPORT:-mutation-ratchet-survivors.md}"

while [ $# -gt 0 ]; do
    case "$1" in
        --budget) BUDGET="$2"; shift 2 ;;
        --max-files) MAX_FILES="$2"; shift 2 ;;
        --dry-run) DRY_RUN=1; shift ;;
        --probe-exclusion)
            shift
            [ $# -gt 0 ] || { echo "mutation_ratchet: --probe-exclusion needs a path" >&2; exit 2; }
            exec dart run zuraffa_mutation_gate:zmutation_gate exclusions --probe "$@"
            ;;
        *) echo "mutation_ratchet: unknown argument: $1" >&2; exit 2 ;;
    esac
done

[ -f "$REGISTRY" ] || { echo "mutation_ratchet: no registry at $REGISTRY" >&2; exit 2; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$REGISTRY" "$WORK/registry.bak"

# --- 2. UNSWEPT SCOPE ENTRIES (a promotion the push twin never graded) ---------
# A scope promotion changes the manifest, not a source, so the push twin that
# grades one push's changed sources grades nothing for it — and when the next
# merge cancels that push run, the promoted file is never graded at all while
# the manifest claims it is (issue #981; #982's `project_validator.dart` is the
# case that shipped). The ledger names what has been graded clean, so whatever
# it does not name is this pass's batch, AHEAD of the backlog: a scoped file
# nobody has graded is a bigger hole than an ungraded backlog entry, and this
# job is the pass that runs when nobody is watching.
WEIGHT_ARGS=()
for table in "${WEIGHTS_TABLES[@]}"; do
    [ -f "$table" ] && WEIGHT_ARGS+=(--weights "$table")
done
python3 "$HERE/mutation_swept_ledger.py" batch \
    --manifest "${SCOPES[0]}" --manifest "${SCOPES[1]}" \
    --ledger "$LEDGER" --budget "$BUDGET" --max-files "$MAX_FILES" \
    ${WEIGHT_ARGS[@]+"${WEIGHT_ARGS[@]}"} > "$WORK/unswept.txt"

MODE=promotion
if [ -s "$WORK/unswept.txt" ]; then
    MODE=unswept
    cp "$WORK/unswept.txt" "$WORK/batch.txt"
    echo "mutation_ratchet: scoped but never graded — the ratchet owns them:"
    sed 's/^/    /' "$WORK/batch.txt"
else
    # --- 1. CENSUS -----------------------------------------------------------------
    # One weights table per package that still has backlog entries. The census runs a
    # no-op sweep, so it counts mutants without grading any of them.
    declare -a PACKAGES=()
    for pkg in zorphy zorphy_annotation zorphy_migrator; do
        if grep -qE "^$pkg/" "$REGISTRY"; then PACKAGES+=("$pkg"); fi
    done
    # The unswept check above already ran, so an empty backlog here means there is
    # nothing left to promote this pass — not that there is nothing to do.
    if [ ${#PACKAGES[@]} -eq 0 ]; then
        echo "mutation_ratchet: the backlog is empty — no promotion to choose"
    fi

    # Each package's table is handed to mutation_ratchet_batch.py under the name the
    # REGISTRY spells it: a census run from `zorphy` measures a sibling package's
    # files as `../<pkg>/lib/…`, and keying those by anything but the registry path
    # reads their mass as 0 — which sorts first, and is how a "zero-mutant" batch of
    # 250 mutants outlived the job's timeout on every run (zorphy#836).
    declare -a CENSUS=()
    # Every census runs from `zorphy`, the package that carries `mutation_test` and
    # the gate; the other packages' trees are reached with `../` entries, which
    # mutation_test resolves against the working directory. (The annotation and
    # migrator packages therefore need no dev dependency of their own to be measured.)
    for pkg in "${PACKAGES[@]}"; do
        # The census writes a mutant into every listed file and restores it, so the
        # same files are the guard's swept paths: refuse to start on a leftover and
        # restore whatever the counting sweep leaves behind (issue #820).
        mapfile -t CENSUS_PATHS < <(grep -oE "^$pkg/[^[:space:]]+" "$REGISTRY")
        files=$(printf '%s\n' "${CENSUS_PATHS[@]}" | sed "s|^$pkg/||")
        case "$pkg" in
            zorphy) prefix="" ;;
            *)      prefix="../$pkg/" ;;
        esac
        xml="$WORK/$pkg-scope.xml"
        {
            echo '<?xml version="1.0" encoding="UTF-8"?>'
            echo '<mutations version="1.2">'
            echo '  <files>'
            printf '%s\n' "$files" | sed "s|^|    <file>$prefix|; s|$|</file>|"
            echo '  </files>'
            echo '  <commands>'
            echo '    <command group="test" expected-return="0">true</command>'
            echo '  </commands>'
            echo '</mutations>'
        } > "$xml"
        bash "$HERE/mutation_tree_guard.sh" --exec "${CENSUS_PATHS[@]}" -- \
            bash -c 'cd zorphy && exec dart run zuraffa_mutation_gate:zmutation_gate --root . --config "$1" --measure-weights "$2" --out "$3"' \
            _ "$xml" "$WORK/$pkg-weights.txt" "$WORK/$pkg-census" >/dev/null 2>&1 || {
                echo "mutation_ratchet: census failed for $pkg" >&2; exit 2; }
        CENSUS+=("--weights" "$pkg=$WORK/$pkg-weights.txt")
    done

    # --- 2b. PROMOTE (choose the cheapest backlog batch) ---------------------------
    # Ascending mass, zero-mutant files first. A file whose mass we failed to measure
    # is skipped rather than guessed. The decision — the keying of each census row
    # and the selection over it — lives in mutation_ratchet_batch.py so it is covered
    # by `zorphy/test/release/mutation_ratchet_batch_test.dart` instead of only by
    # whichever batch the next scheduled run happened to pick.
    python3 "$HERE/mutation_ratchet_batch.py" --registry "$REGISTRY" \
        --budget "$BUDGET" --max-files "$MAX_FILES" ${CENSUS[@]+"${CENSUS[@]}"} \
        > "$WORK/batch.txt"

    if [ ! -s "$WORK/batch.txt" ]; then
        echo "mutation_ratchet: no promotable batch within budget $BUDGET"; exit 0
    fi
    echo "mutation_ratchet: batch (mutants, file):"
    sed 's/^/    /' "$WORK/batch.txt"
fi
[ "$DRY_RUN" -eq 1 ] && exit 0

# --- 3. SWEEP ------------------------------------------------------------------
# The sweep writes each mutant into the real source file and restores it
# afterwards, so a batch that is killed mid-run — or one that merely finishes —
# can leave a mutant in the tree, and a restarted sweep then reads it as the
# ORIGINAL (issue #820). Every path this batch will write into is guarded: the
# sweep refuses to start on an already-mutated file, and the restore runs on the
# way out whatever the ending is.
BATCH_PATHS=()
while IFS=$'\t' read -r _count path; do
    [ -n "${path:-}" ] && BATCH_PATHS+=("$path")
done < "$WORK/batch.txt"
bash "$HERE/mutation_tree_guard.sh" --check "${BATCH_PATHS[@]}"
# The sweep's pid while it runs, so the EXIT handler can STOP it before it
# restores: a restore that runs while the sweep is alive would be overwritten
# by the sweep's next mutant.
SWEEP_PID=""
restore_batch() {
    local status=$?
    if [ -n "$SWEEP_PID" ] && kill -0 "$SWEEP_PID" 2>/dev/null; then
        kill -TERM -- "-$SWEEP_PID" 2>/dev/null || kill -TERM "$SWEEP_PID" 2>/dev/null || true
        wait "$SWEEP_PID" 2>/dev/null || true
        if [ "$status" -eq 0 ]; then status=143; fi
    fi
    SWEEP_PID=""
    if ! bash "$HERE/mutation_tree_guard.sh" --restore "${BATCH_PATHS[@]}"; then
        if [ "$status" -eq 0 ]; then status=1; fi
    fi
    # A second `trap … EXIT` REPLACES the cleanup handler installed when $WORK
    # was minted (bash keeps one handler per signal), so the census work dir is
    # removed here or not at all.
    rm -rf "$WORK"
    exit "$status"
}
trap restore_batch EXIT

# Move each file from the registry into the manifest that owns its tree, then sweep
# only that package.
promote() {
    local path="$1"
    case "$path" in
        zorphy_migrator/*)   manifest="zorphy_migrator/mutation-scope.xml"; entry="lib/${path#zorphy_migrator/lib/}" ;;
        zorphy_annotation/*) manifest="zorphy/mutation-scope.xml";         entry="../${path#zorphy/}" ;;
        zorphy/*)            manifest="zorphy/mutation-scope.xml";         entry="lib/${path#zorphy/lib/}" ;;
        *) echo "mutation_ratchet: cannot place $path" >&2; return 1 ;;
    esac
    python3 - "$manifest" "$entry" <<'PY'
import sys
manifest, entry = sys.argv[1], sys.argv[2]
src = open(manifest).read()
if f'<file>{entry}</file>' in src: sys.exit(0)
marker = '  </files>'
open(manifest, 'w').write(src.replace(marker, f'    <file>{entry}</file>\n{marker}', 1))
PY
    strip_registry "$path"
}

strip_registry() {
    local path="$1"
    grep -v "^$path	" "$REGISTRY" > "$WORK/registry.new" || true
    mv "$WORK/registry.new" "$REGISTRY"
}

declare -a PROMOTED=()
while IFS=$'\t' read -r _count path; do
    [ -z "$path" ] && continue
    case "$path" in
        zorphy_migrator/*) pkg=zorphy_migrator ;;
        *) pkg=zorphy ;;
    esac
    if [ "$MODE" = "promotion" ]; then
        promote "$path" && PROMOTED+=("$pkg")
    else
        # An unswept entry is already in a manifest; there is nothing to move
        # into it and no backlog row to strip. The batch is the package list.
        PROMOTED+=("$pkg")
    fi
done < "$WORK/batch.txt"

fail_verdict() {
    local why="$1"
    cp "$WORK/registry.bak" "$REGISTRY"
    git checkout -- zorphy/mutation-scope.xml zorphy_migrator/mutation-scope.xml 2>/dev/null || true
    git checkout -- "$LEDGER" 2>/dev/null || true
    [ -f "$WORK/weights.bak" ] && cp "$WORK/weights.bak" "zorphy/mutation-weights.txt"
    echo "mutation_ratchet: $why — batch reverted"
    exit 1
}

# A promotion is not finished until the partition knows about it: a scoped file
# with no row in `zorphy/mutation-weights.txt` sweeps with mass 0 and lands in
# whichever slice has room, and `zorphy/test/release/mutation_weights_inventory_test.dart`
# fails on exactly that. Re-measure BEFORE the sweep: that inventory test is part
# of the `dart test` the sweep grades every mutant by, so a promoted file without a
# row fails the suite on unmutated source and mutation_test aborts with "Running
# the test commands failed with unmodified code!" before grading a single mutant.
#
# Only a PROMOTION changes the manifest. An unswept pass moves nothing, so a
# census there would rewrite the weights table into the ledger PR for no reason
# and its failure would exit before the file it was meant to grade (review on
# #986). The table is left exactly as it is in that mode.
WEIGHTS_TABLE="zorphy/mutation-weights.txt"
if [ "$MODE" = "promotion" ] && [ -f "$WEIGHTS_TABLE" ]; then
    cp "$WEIGHTS_TABLE" "$WORK/weights.bak"
    # The re-measure is a census as well: it writes a mutant into every scoped
    # file and restores it, so it runs behind the same guard.
    mapfile -t REWEIGH_PATHS < <(
        sed -n 's|.*<file>\(.*\)</file>.*|\1|p' zorphy/mutation-scope.xml \
            | while IFS= read -r entry; do
                case "$entry" in
                    ../*) printf '%s\n' "${entry#../}" ;;
                    *)    printf '%s\n' "zorphy/$entry" ;;
                esac
            done
    )
    if bash "$HERE/mutation_tree_guard.sh" --exec "${REWEIGH_PATHS[@]}" -- \
            bash -c 'cd zorphy && exec dart run zuraffa_mutation_gate:zmutation_gate --root . --config mutation-scope.xml --measure-weights "$1" --out "$2"' \
            _ "$WORK/rewoven.txt" "$WORK/reweigh" >/dev/null 2>&1; then
        cp "$WORK/rewoven.txt" "$WEIGHTS_TABLE"
    else
        cp "$WORK/registry.bak" "$REGISTRY"
        git checkout -- zorphy/mutation-scope.xml zorphy_migrator/mutation-scope.xml 2>/dev/null || true
        echo "mutation_ratchet: could not re-measure $WEIGHTS_TABLE — batch reverted" >&2
        exit 1
    fi
fi

: > "$REPORT"
# A sweep that exits nonzero has not graded its batch, whatever the XML says: a
# crash can leave a report with no failures, and recording that batch would put
# survivors behind a ledger row that claims they are dead (review on #986).
SWEEP_FAILED=0
for pkg in $(printf '%s\n' "${PROMOTED[@]}" | sort -u); do
    echo "mutation_ratchet: sweeping $pkg"
    manifest="$pkg/mutation-scope.xml"
    if [ "$pkg" = "zorphy" ]; then
        # The `zorphy` manifest also owns the annotation tree through `../`
        # entries, so a batch of annotation files is swept from here too.
        manifest="zorphy/mutation-scope.xml"
    fi
    python3 - "$manifest" "$WORK/batch.txt" "$WORK/batch.xml" "$pkg" <<'PYEOF'
import os, re, sys
manifest, batchfile, out, pkg = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
src = open(manifest).read()
commands = re.search(r'<commands>.*?</commands>', src, re.S).group(0)
entries = []
for line in open(batchfile):
    line = line.strip()
    if not line: continue
    _count, path = line.split('\t', 1)
    if pkg == 'zorphy_migrator':
        if not path.startswith('zorphy_migrator/'): continue
        entries.append('lib/' + path[len('zorphy_migrator/lib/'):])
    else:
        if path.startswith('zorphy/'):
            entries.append('lib/' + path[len('zorphy/lib/'):])
        elif path.startswith('zorphy_annotation/'):
            entries.append('../' + path)
# `working-directory` is resolved against this manifest's own directory, and this
# manifest lives in $WORK — so `.` would point at a temp dir with no pubspec and
# the sweep would abort before grading anything. Pin it to the package instead.
pkg_abs = os.path.abspath(pkg)
if re.search(r'working-directory="', commands):
    commands = re.sub(r'working-directory="[^"]*"',
                      'working-directory="%s"' % pkg_abs, commands)
else:
    commands = commands.replace('<command ', '<command working-directory="%s" ' % pkg_abs)
with open(out, 'w') as handle:
    handle.write('<?xml version="1.0" encoding="UTF-8"?>\n<mutations version="1.2">\n  <files>\n')
    handle.write(''.join(f'    <file>{e}</file>\n' for e in entries))
    handle.write('  </files>\n  ' + commands + '\n</mutations>\n')
PYEOF
    # Backgrounded under monitor mode so the handler above can reach it: with
    # its own process group the sweep is stopped with one TERM to the group,
    # and wait guarantees it is gone before the restore.
    set -m
    ( cd "$pkg" && rm -rf mutation-out \
        && exec dart run mutation_test "$WORK/batch.xml" -f all -o mutation-out ) >"$WORK/sweep.log" 2>&1 &
    SWEEP_PID=$!
    set +m
    sweep_status=0
    wait "$SWEEP_PID" || sweep_status=$?
    SWEEP_PID=""
    [ "$sweep_status" -eq 0 ] || SWEEP_FAILED=1
    # The report reader lives in mutation_ratchet_report.py so its MISSING
    # REPORT branch is covered by `zorphy/test/release/mutation_ratchet_report_test.dart`
    # instead of only by a crashed sweep.
    python3 "$HERE/mutation_ratchet_report.py" "$pkg/mutation-out" "$REPORT" \
        "$sweep_status" "$WORK/sweep.log" "$WORK/batch.xml"
done

if [ -s "$REPORT" ]; then
    echo "mutation_ratchet: survivors — the batch cannot land yet:"
    grep -E "^File:|^Line:|^Mutation:" "$REPORT" | sed 's/^/    /'
    fail_verdict "survivors in the graded batch"
fi

if [ "$SWEEP_FAILED" -ne 0 ]; then
    fail_verdict "a package sweep exited nonzero"
fi

# --- 4. VERDICT: a clean batch is recorded in BOTH modes -----------------------
# The ledger row is what stops the next pass from treating this batch as
# unswept. Recording it only in `unswept` mode leaves every promoted file in the
# manifest but not in the ledger, so the next run sweeps them again instead of
# working the backlog (review on #986).
RECORD=()
while IFS=$'\t' read -r _count path; do
    [ -n "$path" ] && RECORD+=(--row "$path")
done < "$WORK/batch.txt"
python3 "$HERE/mutation_swept_ledger.py" record --ledger "$LEDGER" "${RECORD[@]}"
echo "mutation_ratchet: recorded $(( ${#RECORD[@]} / 2 )) scoped file(s) as graded"

if [ "$MODE" = "unswept" ]; then
    # --- 4a. VERDICT: a scoped file that had never been graded is now graded ---
    # Nothing moves: the entry is already in the manifest and no backlog row
    # exists. What this pass contributes is the claim that its mutants are dead,
    # which is the ledger row just written — so the next pass stops asking.
    exit 0
fi

# --- 4b. VERDICT: a promoted batch is not landed until the budget moves -------
python3 - "$REGISTRY" <<'PY'
import re, sys
registry = sys.argv[1]
count = sum(1 for l in open(registry) if l.strip() and not l.startswith('#'))
test = 'zorphy/test/release/mutation_scope_inventory_test.dart'
src = open(test).read()
src = re.sub(r'const int mutationBacklogBudget = \d+;',
             f'const int mutationBacklogBudget = {count};', src, count=1)
open(test, 'w').write(src)
print(f'mutation_ratchet: backlog now {count} entries, budget lowered to {count}')
PY

echo "mutation_ratchet: batch landed cleanly"
