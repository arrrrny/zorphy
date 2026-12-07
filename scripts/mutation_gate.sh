#!/usr/bin/env bash
# mutation_gate.sh — 100% mutation merge gate (issue #423, AC3 of epic #415).
#
# The TDD gate is only real if the mutation score is enforced, not baselined:
# a PR that touches the runtime-scope lib sources MUST carry evidence that the
# scoped mutation sweep still kills 100% of the runtime mutants. Deterministic,
# no LLM — it diffs the PR's changed paths against the mutation scope and reads
# the committed mutation-test xunit report; it fails closed — a missing, stale
# or gapped report is a gap, never an assumption.
#
# Scope (issue #395): the mutation scope is `test/runtime/` + the pure-unit
# lib sources it covers. Proof-layer sources (`lib/src/generation/`,
# `lib/src/parser/`, and the intractable codegen emitters under
# `lib/src/emission/`) are excluded by declared scope — they are
# mutation-intractable (process-spawning proof layer) and reported, never
# hidden. The two runtime-covered emitters `mutation-scope.xml` mutates
# (`emitter.dart`, `polymorphic_patch_emitter.dart`) stay in scope. A PR
# touching only excluded sources is exempt.
#
# Usage:
#   bash scripts/mutation_gate.sh --base <ref> --head <ref> [--report <path>]
#       [--require-report] [--scope <manifest>] [--lib-path <dir>]...
#       [--shard <i>/<n>]
#   bash scripts/mutation_gate.sh --emit-shard-config <i>/<n> <out.xml>
#
# `--base`/`--head` default to the current branch's merge base with the default
# branch and HEAD, so CI can call it with no arguments on a PR checkout.
# `--report` defaults to `mutation-test-report.xml` at the repo root.
# `--scope` overrides the scope manifest (default `zorphy/mutation-scope.xml`).
# `--lib-path` (repeatable) replaces the default protected lib trees, so the
# same gate can be invoked per package (e.g. `--lib-path zorphy_migrator/lib`).
# `--shard i/n` restricts the gate to shard i of n: the scope manifest's files
# are sorted by path (LC_ALL=C) and entry k (0-based) belongs to shard k % n.
# The completeness pass then checks only the shard's files, and a shard whose
# files are ALL zero-mutant passes with an empty report (the full scope never
# is, so the fail-closed empty-report rule stands outside shard mode). CI shard
# jobs derive their sweep manifests with `--emit-shard-config` so the partition
# used by the sweep and the gate is identical by construction.
#
# Exit 0 = pass (no runtime-scope change, or a 100% report for the scope).
# Exit 1 = fail (runtime-scope change below 100%, or a missing/stale report).
set -euo pipefail

# The repository under test is the current working directory (CI runs this from
# the PR checkout; the test runs it with the temp repo as cwd).
ROOT_DIR="$(pwd)"

BASE=""
HEAD="HEAD"
REPORT="mutation-test-report.xml"
SCOPE_FILE="zorphy/mutation-scope.xml"
REQUIRE_REPORT=0
LIB_PATHS_OVERRIDE=()
SHARD_I=-1
SHARD_N=0
EMIT_SHARD=""
EMIT_OUT=""
# Parses "<i>/<n>" into the global pair; anything else is a hard error.
parse_shard() {
    local spec="$1"
    if ! [[ "$spec" =~ ^([0-9]+)/([0-9]+)$ ]]; then
        echo "mutation_gate: malformed shard spec '$spec' (expected <i>/<n>)" >&2
        exit 2
    fi
    SHARD_I="${BASH_REMATCH[1]}"
    SHARD_N="${BASH_REMATCH[2]}"
    if [ "$SHARD_N" -lt 1 ]; then
        echo "mutation_gate: shard count must be >= 1 (got $SHARD_N)" >&2
        exit 2
    fi
    if [ "$SHARD_I" -ge "$SHARD_N" ]; then
        echo "mutation_gate: shard index $SHARD_I out of range for $SHARD_N shards" >&2
        exit 2
    fi
}
while [ $# -gt 0 ]; do
    case "$1" in
        --base) BASE="$2"; shift 2 ;;
        --head) HEAD="$2"; shift 2 ;;
        --report) REPORT="$2"; shift 2 ;;
        --scope) SCOPE_FILE="$2"; shift 2 ;;
        --lib-path) LIB_PATHS_OVERRIDE+=("$2"); shift 2 ;;
        --require-report) REQUIRE_REPORT=1; shift ;;
        --shard) parse_shard "$2"; shift 2 ;;
        --emit-shard-config)
            parse_shard "$2"
            EMIT_SHARD=1
            EMIT_OUT="$3"
            shift 3
            ;;
        *) echo "mutation_gate: unknown argument: $1" >&2; exit 2 ;;
    esac
done

# Lists the scope manifest's files (extracted per match, so entries packed on
# one line still parse; an entry the extraction pattern cannot match at all —
# e.g. one with nested child elements — is a hard error, never a silent skip).
scope_file_targets() {
    local total matched
    total="$(grep -o '<file>' "$SCOPE_FILE" | wc -l | tr -d ' ' || true)"
    matched="$(grep -o '<file>[^<]*</file>' "$SCOPE_FILE" | wc -l | tr -d ' ' || true)"
    if [ "$total" != "$matched" ]; then
        echo "mutation_gate: FAIL — $SCOPE_FILE has <file> entries this gate cannot parse (nested elements inside <file> are unsupported)." >&2
        exit 1
    fi
    grep -o '<file>[^<]*</file>' "$SCOPE_FILE" \
        | sed 's:^<file>\(.*\)</file>$:\1:' || true
}

# Shard i of n owns sorted scope entry k iff k % n == i (k 0-based, LC_ALL=C
# sort — stable for any append-only manifest). EXCEPTION: the LAST shard index
# (n-1) is reserved as a dedicated shard for the pathological heavy file
# `lib/src/merge/declaration_scanner.dart` (specs/440: its 143-mutant sweep
# exceeds the 6h GitHub job cap when interleaved with other files — it gets a
# whole runner to itself). That file is pinned to the last shard and the
# remaining files are partitioned k % (n-1) over shards 0..n-2. n=1 keeps the
# old behaviour (everything in shard 0) because there is no spare index.
DEDICATED_FILE="lib/src/merge/declaration_scanner.dart"
shard_targets() {
    local entries has_dedicated
    entries="$(scope_file_targets | LC_ALL=C sort)"
    # The dedicated last shard only exists when the heavy file IS in scope;
    # a scope without it keeps the uniform k % n partition (legacy behaviour).
    has_dedicated=0
    if printf '%s\n' "$entries" | grep -Fxq "$DEDICATED_FILE"; then
        has_dedicated=1
    fi
    if [ "$has_dedicated" -eq 1 ] && [ "$SHARD_I" -eq $((SHARD_N - 1)) ]; then
        printf '%s\n' "$entries" | grep -Fx "$DEDICATED_FILE"
        return
    fi
    printf '%s\n' "$entries" | grep -Fvx "$DEDICATED_FILE" \
        | awk -v i="$SHARD_I" -v n="$((SHARD_N - has_dedicated))" \
            '{ if ((NR - 1) % n == i) print }'
}

# Whether the sparse dedicated partition is active for this invocation (the
# heavy file is in scope AND n > 1): sparse shards (owning zero files) are a
# VALID shape there, not a misconfiguration — the real scope has fewer files
# than shards when a dedicated index is carved out.
sparse_partition() {
    [ "$SHARD_N" -gt 1 ] || return 1
    scope_file_targets | LC_ALL=C sort | grep -Fxq "$DEDICATED_FILE"
}

# Pure filter mode: write the shard's sweep manifest and exit before any git or
# report handling, so CI shard jobs and the gate partition agree by construction.
if [ -n "$EMIT_SHARD" ]; then
    if [ ! -f "$SCOPE_FILE" ]; then
        echo "mutation_gate: FAIL — mutation scope manifest is missing at $SCOPE_FILE." >&2
        exit 1
    fi
    owned="$(shard_targets)"
    if [ -z "$owned" ] && ! sparse_partition; then
        echo "mutation_gate: FAIL — shard $SHARD_I/$SHARD_N owns zero scope files." >&2
        exit 1
    fi
    if grep -Eq '</file>.*<file>' "$SCOPE_FILE"; then
        echo "mutation_gate: FAIL — $SCOPE_FILE packs multiple <file> entries on one line; emit needs one entry per line." >&2
        exit 1
    fi
    GATE_OWNED="$owned" awk '
        BEGIN {
            n = split(ENVIRON["GATE_OWNED"], arr, "\n")
            for (k = 1; k <= n; k++) if (arr[k] != "") keep[arr[k]] = 1
        }
        /<file>/ {
            path = $0
            sub(/^.*<file>/, "", path)
            sub(/<\/file>.*$/, "", path)
            if (path in keep) print
            next
        }
        { print }
    ' "$SCOPE_FILE" > "$EMIT_OUT"
    echo "mutation_gate: shard $SHARD_I/$SHARD_N config written to $EMIT_OUT ($(printf '%s\n' "$owned" | grep -c . || true) files)"
    exit 0
fi

# Resolve the base ref when the caller did not name one: the merge base with the
# default branch (origin/master, else master). A missing base is a hard error —
# the gate cannot fail closed against an unknown diff.
if [ -z "$BASE" ]; then
    if git -C "$ROOT_DIR" rev-parse --verify -q origin/master >/dev/null; then
        DEFAULT_REF="origin/master"
    elif git -C "$ROOT_DIR" rev-parse --verify -q master >/dev/null; then
        DEFAULT_REF="master"
    else
        echo "mutation_gate: no base ref and no origin/master|master to diff against" >&2
        exit 2
    fi
    BASE="$(git -C "$ROOT_DIR" merge-base "$DEFAULT_REF" "$HEAD" 2>/dev/null || true)"
    if [ -z "$BASE" ]; then
        echo "mutation_gate: could not compute merge base with $DEFAULT_REF" >&2
        exit 2
    fi
fi

# The lib trees whose behavior the gate protects. A change under any of these
# without a 100% report for the mutation scope fails the gate. `--lib-path`
# replaces the defaults for a per-package invocation (the report/scope pair
# given to the same invocation must have been produced from that tree).
LIB_PATHS=(
    "zorphy/lib"
    "zorphy_annotation/lib"
)
if [ -n "${LIB_PATHS_OVERRIDE[*]:-}" ]; then
    LIB_PATHS=("${LIB_PATHS_OVERRIDE[@]}")
fi

# The mutation scope inside the lib trees (issue #395, scope C): the pure-unit
# sources `test/runtime/` covers. Proof-layer subtrees are excluded by declared
# scope — a change confined to them is exempt. The single source of truth for
# what is mutated is `zorphy/mutation-scope.xml`; this list must stay a subset
# of its complement. `generation/` is wholly intractable (no scope file lives
# there), so it is excluded by directory. `parser/` is NO LONGER wholly
# excluded: `mutation-scope.xml` now mutates `parser/archetype_parser.dart`
# (runtime-covered by `archetype_parser_evaluated_test.dart`), so a change to
# that file must fire the gate — excluding the whole directory would reopen the
# hole this scope entry exists to close (issue #468). specs/440 row 27 extends
# that to `parser/hierarchy_resolver.dart`, covered by
# `hierarchy_resolver_evaluated_test.dart`. `emission/` is NOT wholly
# excluded: `mutation-scope.xml` mutates `emitter.dart` and
# `polymorphic_patch_emitter.dart` (both runtime-covered), so only the
# intractable codegen emitters in that directory are excluded by name.
SCOPE_EXCLUDES=(
    "zorphy/lib/src/generation/"
    "zorphy/lib/src/emission/archetype_composer\.dart"
    "zorphy/lib/src/emission/boundary_codec_emitter\.dart"
    "zorphy/lib/src/emission/emission_name_helpers\.dart"
    "zorphy/lib/src/emission/entity_descriptor_generator\.dart"
    "zorphy/lib/src/emission/entity_fields_generator\.dart"
    "zorphy/lib/src/emission/json_pointer_emitter\.dart"
    "zorphy/lib/src/emission/lens_emitter\.dart"
    "zorphy/lib/src/emission/polymorphic_class_emitter\.dart"
    "zorphy/lib/src/emission/polymorphic_matcher_emitter\.dart"
    "zorphy/lib/src/emission/polymorphic_morphing_emitter\.dart"
)

# Changed paths in the PR (base..head), scoped to the lib trees. A failed
# comparison (an invalid base ref, a git error) is propagated as a hard error —
# never suppressed into an empty result that would silently pass the gate.
if ! CHANGED_LIB="$(
    git -C "$ROOT_DIR" diff --name-only "$BASE..$HEAD" -- "${LIB_PATHS[@]}"
)"; then
    echo "mutation_gate: FAIL — git diff $BASE..$HEAD failed (invalid base ref?)." >&2
    exit 2
fi

# Drop the proof-layer paths from the changed set: they are excluded from
# mutation by declared scope.
CHANGED_RUNTIME=""
if [ -n "$CHANGED_LIB" ]; then
    CHANGED_RUNTIME="$(printf '%s\n' "$CHANGED_LIB" | grep -Ev "^($(IFS='|'; echo "${SCOPE_EXCLUDES[*]}"))" || true)"
fi

# No runtime-scope change → nothing to gate.
if [ -z "$CHANGED_RUNTIME" ] && [ "$REQUIRE_REPORT" -eq 0 ]; then
    echo "mutation_gate: no runtime-scope lib/ change in $BASE..$HEAD — pass"
    exit 0
fi

# The report must exist. Fail closed: a runtime-scope change with no report is
# a gap, not an assumption. The path is relative to the repo (cwd), matching
# the committed `zorphy/mutation-test-report.xml` the CI job generates.
if [ ! -f "$REPORT" ]; then
    echo "mutation_gate: FAIL — runtime-scope lib/ changed but no mutation report at $REPORT." >&2
    echo "  Changed runtime-scope paths:" >&2
    printf '%s\n' "$CHANGED_RUNTIME" | sed 's/^/    /' >&2
    echo "  Generate one with the scoped sweep (scripts/mutation_gate.sh --help" >&2
    echo "  or .specify/memory/tdd-profile.md 'mutation:') and commit it." >&2
    exit 1
fi

if [ ! -f "$SCOPE_FILE" ]; then
    echo "mutation_gate: FAIL — mutation scope manifest is missing at $SCOPE_FILE." >&2
    exit 1
fi

HTML_REPORT="$(dirname "$REPORT")/mutation-test-report.html"
if [ ! -f "$HTML_REPORT" ]; then
    echo "mutation_gate: FAIL — HTML completeness report is missing at $HTML_REPORT." >&2
    exit 1
fi

# Bind the report pair to the exact commit under review. CI generates both
# reports in a fresh output directory and writes this marker after the sweep, so
# stale reports from another commit cannot satisfy the completeness fallback.
RUN_HEAD_FILE="$(dirname "$REPORT")/mutation-run.head"
if [ ! -f "$RUN_HEAD_FILE" ]; then
    echo "mutation_gate: FAIL — mutation run marker is missing at $RUN_HEAD_FILE." >&2
    exit 1
fi
REPORT_HEAD="$(tr -d '[:space:]' < "$RUN_HEAD_FILE")"
EXPECTED_HEAD="$(git -C "$ROOT_DIR" rev-parse "$HEAD")"
if [ "$REPORT_HEAD" != "$EXPECTED_HEAD" ]; then
    echo "mutation_gate: FAIL — mutation report $REPORT_HEAD does not match HEAD $EXPECTED_HEAD." >&2
    echo "  Regenerate the report pair from the exact commit under review." >&2
    exit 1
fi

SCOPE_TARGETS="$(scope_file_targets)"
if [ -z "$SCOPE_TARGETS" ]; then
    echo "mutation_gate: FAIL — mutation scope manifest $SCOPE_FILE lists no files." >&2
    exit 1
fi
if [ "$SHARD_N" -gt 0 ]; then
    SCOPE_TARGETS="$(shard_targets)"
    if [ -z "$SCOPE_TARGETS" ] && ! sparse_partition; then
        echo "mutation_gate: FAIL — shard $SHARD_I/$SHARD_N owns zero scope files." >&2
        exit 1
    fi
fi

ZERO_MUTANT_FILES="$(
    # mutation_test 1.8.1 emits each file row across multiple lines and nests a
    # detection-rate table inside it. Track row depth so the nested </tr> does
    # not end the file row before its killed / total counts are reached.
    awk '
        /<td[^>]*class="FileLink"/ {
            path = $0
            sub(/^.*<a [^>]*>/, "", path)
            sub(/<\/a>.*$/, "", path)
            current = path
            depth = 1
            if ($0 ~ /0 \/ 0/) zero[current] = 1
            next
        }
        depth > 0 {
            if ($0 ~ /0 \/ 0/) zero[current] = 1
            opens = gsub(/<tr[ >]/, "")
            closes = gsub(/<\/tr>/, "")
            depth += opens - closes
            if (depth <= 0) { depth = 0; current = "" }
        }
        END { for (path in zero) print path }
    ' "$HTML_REPORT"
)"

MISSING_SCOPE_FILES=""
while IFS= read -r target; do
    [ -z "$target" ] && continue
    if grep -Fq "classname=\"$target\"" "$REPORT"; then
        continue
    fi
    if grep -Fxq "$target" <<< "$ZERO_MUTANT_FILES"; then
        continue
    fi
    MISSING_SCOPE_FILES="${MISSING_SCOPE_FILES}${target}"$'\n'
done <<< "$SCOPE_TARGETS"

if [ -n "$MISSING_SCOPE_FILES" ]; then
    echo "mutation_gate: FAIL — report $REPORT does not include every scoped source file:" >&2
    printf '%s' "$MISSING_SCOPE_FILES" | sed 's/^/    /' >&2
    exit 1
fi

# Parse the xunit totals mutation_test emits (`-f xunit`): one <testsuite>
# per mutation rule, each carrying tests="N" failures="F" errors="E".
# `tests` counts every mutant. In mutation_test's xunit (xunit_report.dart +
# file_mutation_results.dart) the per-suite attributes are:
#   failures = undetectedCount            (survivors — tests passed anyway)
#   errors   = blockedCount = timeout + notCovered
# so `failures + errors` is the NOT-killed count; a killed mutant contributes
# to neither (it carries no failure/error child). Killed = tests - failures -
# errors. Sum across ALL suites — the report groups mutants by rule
# (builtin.and, builtin.op.eq, …), so the first suite alone is never the total.
TESTS="$(
    grep -o 'tests="[0-9]*"' "$REPORT" | grep -o '[0-9]*' \
        | awk '{s+=$1} END {print s+0}' || true
)"
FAILURES="$(
    grep -o 'failures="[0-9]*"' "$REPORT" | grep -o '[0-9]*' \
        | awk '{s+=$1} END {print s+0}' || true
)"
ERRORS="$(
    grep -o 'errors="[0-9]*"' "$REPORT" | grep -o '[0-9]*' \
        | awk '{s+=$1} END {print s+0}' || true
)"

if [ -z "$TESTS" ] || [ -z "$FAILURES" ] || [ -z "$ERRORS" ]; then
    echo "mutation_gate: FAIL — could not parse xunit totals from $REPORT." >&2
    echo "  Expected a mutation_test -f xunit report with tests/failures/errors." >&2
    exit 1
fi

if [ "$TESTS" -eq 0 ]; then
    # Shard mode: a shard can legitimately own ONLY zero-mutant files (pure
    # barrels), in which case its sweep has no mutants to record. The waiver
    # requires HTML 0/0 evidence for every file the shard owns — the same
    # evidence the completeness pass accepts — so an empty or truncated shard
    # report still fails closed.
    if [ "$SHARD_N" -gt 0 ]; then
        ALL_ZERO=1
        while IFS= read -r target; do
            [ -z "$target" ] && continue
            grep -Fxq "$target" <<< "$ZERO_MUTANT_FILES" || { ALL_ZERO=0; break; }
        done <<< "$SCOPE_TARGETS"
        if [ "$ALL_ZERO" -eq 1 ]; then
            echo "mutation_gate: pass — shard $SHARD_I/$SHARD_N owns only zero-mutant files"
            exit 0
        fi
    fi
    echo "mutation_gate: FAIL — the mutation report records 0 mutants for the scope." >&2
    echo "  A runtime-scope change needs a real sweep, not an empty report." >&2
    exit 1
fi

# `failures + errors` is the NOT-killed count (survivors + blocked); a mutant
# is killed only when it appears in neither. Fail closed unless every mutant
# was killed — i.e. failures + errors must be 0.
NOT_KILLED=$(( FAILURES + ERRORS ))
if [ "$NOT_KILLED" -ne 0 ]; then
    echo "mutation_gate: FAIL — $NOT_KILLED mutant(s) of $TESTS NOT killed in the mutation scope" >&2
    echo "  ($FAILURES undetected survivor(s) + $ERRORS blocked/timeout(s))." >&2
    echo "  Changed runtime-scope paths:" >&2
    printf '%s\n' "$CHANGED_RUNTIME" | sed 's/^/    /' >&2
    echo "  Every runtime-scope mutant must be killed; see $REPORT for the survivors." >&2
    exit 1
fi

echo "mutation_gate: pass — 100% of $TESTS mutants killed in the mutation scope"
exit 0
