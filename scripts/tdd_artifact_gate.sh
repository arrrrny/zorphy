#!/usr/bin/env bash
# tdd_artifact_gate.sh — TDD artifact merge gate (issue #392, scope A).
#
# A PR that touches `zorphy/lib/**` or `zorphy_annotation/lib/**` MUST carry at
# least one cycle-log ADDED in the same PR, in any location the repo uses —
# `specs/*/tdd/cycle-log.md`, `zorphy/specs/*/tdd/cycle-log.md`, or
# `zorphy_annotation/specs/*/tdd/cycle-log.md` — with a RED record (a
# `**RED evidence**` marker plus the failing command/output) for each behavior
# it adds or changes. A RED record is one of four shapes: (1) a test failure,
# (2) a behaviour-preserving mutation sweep under the unchanged-test lock,
# (3) an analyze-based red (`dart analyze` reporting a non-zero issue count
# before the fix — the generated code did not compile; no unchanged-test lock), or
# (4) a detection-neutral pure move — accepted under the unchanged-test lock
# in two disjoint evidence levels: the strict #1727 form (a
# `(detection-neutral pure move)` marker with a byte-exact reassembly,
# paired-test green and a base==HEAD undetected count) or the #1725 loose form
# (a `(detection-neutral)` / `(behaviour-preserving)` marker with equal
# non-zero base/head counts and no head `0`). Shapes 1-3 cannot honestly
# accept a neutral move (no failing test, no survivor drop, no analyze red),
# so shape 4 exists for exactly that case.
# zorphy was ~85% TDD because the discipline was opt-in and unaudited; this gate
# makes it mechanical — CI, not memory, enforces it.
#
# Deterministic, no LLM: it diffs the PR's changed paths against the cycle-log
# diff and fails closed — missing evidence is a gap, never an assumption.
#
# Usage:
#   bash scripts/tdd_artifact_gate.sh --base <ref> --head <ref> [--exact-base]
#
# `--base`/`--head` default to the current branch's merge base with the default
# branch and HEAD, so CI can call it with no arguments on a PR checkout.
#
# `--exact-base` (requires an explicit `--base`) diffs `<base>..<head>` verbatim
# instead of normalizing `<base>` to its merge base with HEAD. Push callers pass
# the push event's `before`..`after` range, which must be preserved exactly: a
# rollback push (before=B, after=ancestor A) normalized to A..A would pass
# silently even though B..A rolled library code back.
#
# Exit 0 = pass (no lib change, or a RED record was added in the same PR).
# Exit 1 = fail (a lib-only change with no RED record added in the same PR).
set -euo pipefail

# The repository under test is the current working directory (CI runs this from
# the PR checkout; the test runs it with the temp repo as cwd). The script's own
# location is irrelevant to which tree is gated.
ROOT_DIR="$(pwd)"

BASE=""
HEAD="HEAD"
EXACT_BASE=0
while [ $# -gt 0 ]; do
    case "$1" in
        --base) BASE="$2"; shift 2 ;;
        --head) HEAD="$2"; shift 2 ;;
        --exact-base) EXACT_BASE=1; shift ;;
        *) echo "tdd_artifact_gate: unknown argument: $1" >&2; exit 2 ;;
    esac
done

if [ "$EXACT_BASE" -eq 1 ] && [ -z "$BASE" ]; then
    echo "tdd_artifact_gate: --exact-base requires an explicit --base" >&2
    exit 2
fi

# Resolve the base ref, then diff `base..HEAD`.
#
# Default (PR callers): normalize the base to the MERGE BASE and diff
# `merge-base..HEAD` — never `<base branch tip>..HEAD`. Two-dot against the
# branch tip makes the PR look like it reverted every commit master landed
# since the branch point: a lib file master changed appears in `CHANGED_LIB`
# even though this PR never touched it, and the gate demands a RED record for
# someone else's behaviour. That is what failed `feat/issue-808`: a docs PR
# whose real diff is 7 files, reported as changing
# `contract_test_ast_emitter.dart` because master had moved under it.
#
# `--exact-base` (push callers): diff the given range verbatim. Normalizing a
# push's `before`..`after` hides a rollback push (before=B, after=ancestor A)
# as A..A even though B..A rolled library code back.
#
# A missing base is a hard error — the gate cannot fail closed against an
# unknown diff.
if [ -z "$BASE" ]; then
    if git -C "$ROOT_DIR" rev-parse --verify -q origin/master >/dev/null; then
        DEFAULT_REF="origin/master"
    elif git -C "$ROOT_DIR" rev-parse --verify -q master >/dev/null; then
        DEFAULT_REF="master"
    else
        echo "tdd_artifact_gate: no base ref and no origin/master|master to diff against" >&2
        exit 2
    fi
else
    DEFAULT_REF="$BASE"
fi
if [ "$EXACT_BASE" -eq 1 ]; then
    BASE="$DEFAULT_REF"
    if ! git -C "$ROOT_DIR" rev-parse --verify -q "$BASE^{commit}" >/dev/null; then
        echo "tdd_artifact_gate: --exact-base '$BASE' is not a valid commit" >&2
        exit 2
    fi
    if ! git -C "$ROOT_DIR" rev-parse --verify -q "$HEAD^{commit}" >/dev/null; then
        echo "tdd_artifact_gate: --exact-base '$HEAD' is not a valid commit" >&2
        exit 2
    fi
else
    BASE="$(git -C "$ROOT_DIR" merge-base "$DEFAULT_REF" "$HEAD" 2>/dev/null || true)"
    if [ -z "$BASE" ]; then
        echo "tdd_artifact_gate: could not compute merge base with $DEFAULT_REF" >&2
        exit 2
    fi
fi

# The lib trees whose behavior the gate protects. A change under any of these
# without a RED record in the same PR fails the gate.
LIB_PATHS=(
    "zorphy/lib"
    "zorphy_annotation/lib"
    "zorphy_migrator/lib"
)

# The test trees. The behaviour-preserving RED path (below) is only allowed when
# no EXISTING test file is Modified in this PR — a pure refactor may add tests
# but must not weaken one, so an unchanged/added-only test diff is the lock that
# keeps "no new unverified behaviour" honest. The changed sources' own mirrored
# pairs are carved out of that lock: AGENTS.md rule 9 requires the pair to move
# with its source, so counting it as a breach would make the two rules
# unsatisfiable together.
TEST_PATHS=(
    "zorphy/test"
    "zorphy_annotation/test"
)

# Changelog / release / dependency bumps are carved out by the caller (title
# prefix or label); the script itself only enforces the lib-vs-RED rule.

# Changed paths in the PR (base..head), scoped to the lib trees. A failed
# comparison (an invalid base ref, a git error) is propagated as a hard error —
# never suppressed into an empty result that would silently pass the gate.
if ! LIB_TOUCHED="$(
    git -C "$ROOT_DIR" diff --name-only "$BASE..$HEAD" -- "${LIB_PATHS[@]}"
)"; then
    echo "tdd_artifact_gate: FAIL — git diff $BASE..$HEAD failed (invalid base ref?)." >&2
    exit 2
fi

# The RED record is evidence for BEHAVIOUR. A diff that only moves whitespace —
# an added blank line, a re-indent — carries none, so demanding evidence for it
# fails a commit that proved nothing and cannot prove anything. That is how a
# merge of `release/3.3.5` turned master red (run 48585239818): the entire lib
# diff was one blank line after an enum member.
#
# So a touched file counts as changed only when its text still differs after
# blank lines are dropped and leading whitespace is stripped. Intra-line spacing
# stays significant, which is what keeps this honest about string literals:
# `"a b"` against `"ab"` is a change, and a re-spaced call (`f(a,b)` against
# `f(a, b)`) is still a change too — a formatter run that reflows code still
# asks for a record, because it can move a string's bytes.
_changed_beyond_whitespace() {
    local path="$1" before after
    before="$(git -C "$ROOT_DIR" show "$BASE:$path" 2>/dev/null \
        | sed -e 's/^[[:space:]]*//' -e '/^[[:space:]]*$/d')" || return 0
    after="$(git -C "$ROOT_DIR" show "$HEAD:$path" 2>/dev/null \
        | sed -e 's/^[[:space:]]*//' -e '/^[[:space:]]*$/d')" || return 0
    [ "$before" != "$after" ]
}

# A release bumps `packageVersion` in `zorphy/lib/src/version.dart` and nothing
# else under lib/ (`scripts/publish.sh` rewrites exactly that constant). It is a
# mechanical release step, not a behaviour change: `check_version_sync.sh` in
# the same job already asserts the three packages agree, and `version_test.dart`
# pins the constant to the pubspec. Demanding RED evidence for a version string
# asks for a failing test that cannot exist, so a push carrying only release
# commits turned master red (run 49131151416, v3.8.3).
#
# The exemption is deliberately narrow: exactly that one file, and only when
# normalizing the constant's value makes the before/after text identical. A
# change to anything else in the file, or a version bump bundled with another
# lib change, still owes a record.
_release_version_bump() {
    local path="$1" before after
    case "$path" in
        zorphy/lib/src/version.dart|zorphy_migrator/lib/src/version.dart) ;;
        *) return 1 ;;
    esac
    before="$(git -C "$ROOT_DIR" show "$BASE:$path" 2>/dev/null)" || return 1
    after="$(git -C "$ROOT_DIR" show "$HEAD:$path" 2>/dev/null)" || return 1
    before="$(printf '%s\n' "$before" \
        | sed -E "s/^(const (String )?packageVersion = ).*/\1'<version>';/")"
    after="$(printf '%s\n' "$after" \
        | sed -E "s/^(const (String )?packageVersion = ).*/\1'<version>';/")"
    [ "$before" = "$after" ]
}

CHANGED_LIB=""
RELEASE_BUMP=0
while IFS= read -r touched; do
    [ -n "$touched" ] || continue
    _changed_beyond_whitespace "$touched" || continue
    if _release_version_bump "$touched"; then
        RELEASE_BUMP=1
        continue
    fi
    CHANGED_LIB="${CHANGED_LIB}${CHANGED_LIB:+$'\n'}${touched}"
done <<< "$LIB_TOUCHED"

# Every lib path was whitespace-only or a release version bump: nothing to gate,
# said out loud so a reader knows the gate looked and found no behaviour rather
# than finding no diff.
if [ -z "$CHANGED_LIB" ] && [ -n "$LIB_TOUCHED" ]; then
    if [ "$RELEASE_BUMP" -eq 1 ]; then
        echo "tdd_artifact_gate: lib/ changed only by a release version bump in $BASE..$HEAD — pass"
    else
        echo "tdd_artifact_gate: lib/ changed only in whitespace in $BASE..$HEAD — pass"
    fi
    exit 0
fi

# No lib change → nothing to gate.
if [ -z "$CHANGED_LIB" ]; then
    echo "tdd_artifact_gate: no lib/ change in $BASE..$HEAD — pass"
    exit 0
fi

# cycle-log.md files ADDED (or modified) in the same PR, in any location the
# repo actually uses: the root `specs/<feature>/tdd/cycle-log.md` (the majority
# of the record) and the package-local `zorphy/specs/...` and
# `zorphy_annotation/specs/...` (e.g. `zorphy/specs/1399-crosslib-abstract-base/
# tdd/cycle-log.md`, the convention #1387/#1399 use). `--diff-filter=AM` selects
# additions and modifications; a RED entry must be added in THIS PR, not merely
# present in the tree from an earlier commit. The pathspec is NOT root-anchored
# to `specs/` alone, or a `zorphy/specs/` cycle-log would be invisible (#1404).
CHANGED_LOGS="$(
    git -C "$ROOT_DIR" diff --name-only --diff-filter=AM "$BASE..$HEAD" \
        -- 'specs/*/tdd/cycle-log.md' \
           'zorphy/specs/*/tdd/cycle-log.md' \
           'zorphy_annotation/specs/*/tdd/cycle-log.md' 2>/dev/null || true
)"

if [ -z "$CHANGED_LOGS" ]; then
    echo "tdd_artifact_gate: FAIL — lib/ changed but no specs/*/tdd/cycle-log.md added in this PR." >&2
    echo "  Changed lib paths:" >&2
    printf '%s\n' "$CHANGED_LIB" | sed 's/^/    /' >&2
    echo "  Each behavior added or changed needs a RED record (the failing" >&2
    echo "  command + output) in specs/<feature>/tdd/cycle-log.md, added in the" >&2
    echo "  same PR. Missing evidence is a gap, not an assumption." >&2
    exit 1
fi

# At least one of the added/modified cycle-logs must carry a RED record ADDED in
# THIS PR's diff: the `**RED evidence**` marker, a failing test command, AND the
# failure output, all within the added (`+`) lines. Inspecting the added patch
# (not the whole file) rejects a title-only edit of a pre-existing log, and
# requiring the failure output alongside the command rejects a log that records
# only a successful command. Fail closed if none do.
RED_FOUND=0

# The 1:1 pair a changed source owes (AGENTS.md rule 9): the source path with
# the leading `lib/` — and a `src/` directly beneath it — replaced by `test/`,
# plus `_test.dart`. `zorphy/lib/src/analysis/foo.dart` →
# `zorphy/test/analysis/foo_test.dart`; `zorphy/lib/validator.dart` →
# `zorphy/test/validator_test.dart`.
#
# A source also pairs with the test that actually asserts it when that test
# predates the mirror layout. `test/runtime/` is the legacy home this repo
# registers by issue in `test/release/tdd_backfill_completeness_test.dart`:
# `lib/src/cli/models/entity_config.dart` is asserted by
# `test/runtime/entity_config_test.dart`, and the mirrored
# `test/cli/models/entity_config_test.dart` does not exist. Printing both keeps
# the carve-out honest for those sources, instead of leaving the
# behaviour-preserving RED path permanently unreachable for every one of them
# (`#615` could not use it for exactly this reason).
pair_path() {
    local src="$1" pkg rest stem
    pkg="${src%%/lib/*}"
    rest="${src#*/lib/}"
    case "$rest" in
        src/*) rest="${rest#src/}" ;;
    esac
    printf '%s/test/%s_test.dart\n' "$pkg" "${rest%.dart}"
    stem="${src##*/}"
    printf '%s/test/runtime/%s_test.dart\n' "$pkg" "${stem%.dart}"
}

# Shape 4's neutrality check (#1727): the record must carry the
# undetected-mutation count on BOTH sides (base and HEAD) and they must be
# EQUAL — detection neutrality means the move changed what the suite catches by
# nothing, so the count cannot move. Each count binds to its own side:
# "Undetected Mutations: N (..) on the base" and "... on HEAD". Both sides must
# be present and every base value equal every HEAD value — a record with two
# base measurements and no HEAD measurement must NOT pass (the counts are bound
# to distinct base AND HEAD sides, #coderabbit 5114583155); a base-only count,
# a moved count, or a single mention all fail. Two measurements on one line
# (separated by ';') are still valid. A loose "survivor" keyword or a single
# number is never enough (the same two-sided discipline as shape 2, whose
# evidence is base>0 -> 0 rather than base==HEAD).
# grep -o (not -c) so two counts on ONE line still count as two occurrences,
# and here-strings (not `printf | grep -q`) so an early-exiting grep can never
# SIGPIPE the writer under pipefail (#1267).
_neutral_counts_equal() {
    local added="$1" base_vals head_vals
    # Per-side counts: the side keyword follows each count on the same line.
    # grep -o takes each measurement; the second grep narrows it to
    # "Undetected Mutations: N" so the "(x%)" percentage digits are not read as
    # counts, and the third extracts N.
    base_vals="$(printf '%s\n' "$added" \
        | grep -oE 'Undetected Mutations: [0-9]+[^;]*on the base' \
        | grep -oE 'Undetected Mutations: [0-9]+' \
        | grep -oE '[0-9]+' | sort -u)"
    head_vals="$(printf '%s\n' "$added" \
        | grep -oE 'Undetected Mutations: [0-9]+[^;]*on HEAD' \
        | grep -oE 'Undetected Mutations: [0-9]+' \
        | grep -oE '[0-9]+' | sort -u)"
    [ -n "$base_vals" ] || return 1
    [ -n "$head_vals" ] || return 1
    [ "$base_vals" = "$head_vals" ]
}

# One shape-4 record block is fully valid (finding 3 affirmative reassembly +
# finding 4 in-record evidence): the reassembly must say YES (byte-identical /
# byte-exact reassembly), not the "NOT byte-exact … differs" failure phrasing,
# and the paired-test green + equal base/HEAD counts must be INSIDE this block.
shape4_block_ok() {
    local block="$1"
    printf '%s\n' "$block" | grep -q 'detection-neutral pure move' || return 1
    printf '%s\n' "$block" | grep -qiE 'byte-identical|byte-exact reassembly' || return 1
    ! printf '%s\n' "$block" | grep -qiE 'NOT byte-exact|behaviour changed|differs' || return 1
    printf '%s\n' "$block" | grep -Eq 'dart test|flutter test' || return 1
    printf '%s\n' "$block" | grep -q 'All tests passed' || return 1
    _neutral_counts_equal "$block"
}

# Evaluate the shape-4 evidence within each shape-4 record block only — never
# consume the green or the counts from another cycle (#coderabbit 5114583164).
# Splits $1 at each '**RED evidence' marker and accepts when ANY shape-4 block
# is fully valid.
shape4_evidence_ok() {
    local added="$1" block="" line
    while IFS= read -r line; do
        if [ "$line" = "@@@SHAPE4BLOCK@@@" ]; then
            shape4_block_ok "$block" && return 0
            block=""
        else
            block="${block}${line}"$'\n'
        fi
    done < <(printf '%s\n' "$added" | awk '
        /^\*\*RED evidence/ { if (buf != "") { print buf; print "@@@SHAPE4BLOCK@@@" } buf = $0; next }
        { buf = buf "\n" $0 }
        END { if (buf != "") print buf }
    ')
    [ -n "$block" ] && shape4_block_ok "$block" && return 0
    return 1
}

# The pairs this PR's own lib changes owe: the ONLY test files its author is
# required to touch in the same change.
REQUIRED_PAIRS=""
while IFS= read -r changed_lib; do
    [ -z "$changed_lib" ] && continue
    REQUIRED_PAIRS="${REQUIRED_PAIRS}$(pair_path "$changed_lib")"$'\n'
done <<< "$CHANGED_LIB"

# The unchanged-test lock: a behaviour-preserving simplification is only a valid
# RED when no EXISTING test file is Modified, Deleted, or Renamed in this PR
# (added tests are fine — a new test cannot weaken an existing one); deleting or
# renaming a non-pair test is the same bypass as modifying it, so all three
# statuses are scanned.
# The changed sources' OWN mirrored pairs are carved out — rule 9 requires that
# pair to move with the source, so refusing it would make the two rules
# unsatisfiable together (the equivalent-mutant flow could never satisfy both).
# The carve-out cannot smuggle a behaviour change in: a weakened pair cannot
# report the HEAD `0 (0.00%)` survivors the record must carry.
MODIFIED_TESTS="$(
    git -C "$ROOT_DIR" diff --name-only --diff-filter=MDR "$BASE..$HEAD" \
        -- "${TEST_PATHS[@]}" 2>/dev/null || true
)"
TESTS_LOCKED=1
while IFS= read -r modified_test; do
    [ -z "$modified_test" ] && continue
    # A here-string, never `printf … | grep -q`: grep exits at the first match
    # and the writer takes SIGPIPE, which `pipefail` reports as a failed
    # pipeline even when the pair matched (#1267). AGENTS.md rule 4 asks for
    # deterministic assertions; check_test_pairing.sh's `in_baseline` avoids
    # the same pipeline for the same reason.
    if ! grep -Fxq -- "$modified_test" <<< "$REQUIRED_PAIRS"; then
        TESTS_LOCKED=0
    fi
done <<< "$MODIFIED_TESTS"
while IFS= read -r log; do
    [ -z "$log" ] && continue
    # The added lines of this log in the base..head patch, with the leading `+`
    # stripped. A new RED record must live entirely in these added lines. A log
    # whose diff is deletions-only (a PR tidying an unrelated spec's log) leaves
    # this pipeline with no `+` line for `grep` to match, so `grep` exits 1 and
    # `pipefail` would propagate that into an `set -e` abort — a silent gate
    # failure with no verdict. The `|| true` (as on the two diffs above) keeps an
    # empty result an empty result, which the `continue` below then skips.
    ADDED="$(
        git -C "$ROOT_DIR" diff "$BASE..$HEAD" -- "$log" 2>/dev/null \
            | grep '^+' | grep -v '^+++' | sed 's/^+//' || true
    )"
    [ -z "$ADDED" ] && continue
    # The RED marker is `**RED evidence` (the closing `**` may be followed by a
    # parenthetical, e.g. `**RED evidence (commands run):**` in the real logs).
    # Require the marker, a test command, and failure output together in the
    # added record — a successful command alone is not RED evidence.
    if printf '%s\n' "$ADDED" | grep -q '\*\*RED evidence' \
        && printf '%s\n' "$ADDED" | grep -Eq 'dart test|flutter test' \
        && printf '%s\n' "$ADDED" \
            | grep -Eq '→.*(\+[0-9]+ -[1-9]|Some tests failed|FAIL|Error:)'; then
        RED_FOUND=1
        break
    fi
    # Behaviour-preserving RED (equivalent-mutant removal, ZFC-017): the
    # executable falsification is the mutation sweep itself
    # (`dart run zuraffa_mutation_test`, or the pre-rename `dart run
    # mutation_test` a historical cycle-log recorded) —
    # survivedCount > 0 on the base, == 0 on HEAD. Allowed ONLY under the
    # unchanged-test lock, so a real behaviour change cannot smuggle itself in
    # (an added production branch spawns mutants an unchanged suite can't kill).
    # Require BOTH sides explicitly — a base `Undetected Mutations: [1-9][0-9]*`
    # count AND a HEAD `0 (0.00%)` line — never a loose `survivor` keyword, so a
    # prose mention ("no survivor remains") or a base-only count cannot pass
    # without the HEAD `0` the PR promises.
    if [ "$TESTS_LOCKED" -eq 1 ] \
        && printf '%s\n' "$ADDED" | grep -q '\*\*RED evidence (behaviour-preserving)' \
        && printf '%s\n' "$ADDED" | grep -Eq 'dart run (zuraffa_)?mutation_test' \
        && printf '%s\n' "$ADDED" \
            | grep -Eq 'Undetected Mutations: [1-9][0-9]*' \
        && printf '%s\n' "$ADDED" | grep -Eq '0 \(0\.00%\)'; then
        RED_FOUND=1
        break
    fi

    # Shape 3 — analyze-based RED (#1404). A generator/emitter change can be
    # red because the GENERATED code did not analyze before the fix; the
    # cycle-log records `dart analyze` reporting a NON-ZERO issue count (e.g.
    # `19 issues`, `1 issue`, `12 errors`) that the fix cleans. That is a real
    # red — the code did not compile — so it is accepted WITHOUT the
    # unchanged-test lock: the analyze red is about generated code compiling,
    # not a weakened test (PR #1401/#1399 carries exactly this: `dart analyze
    # lib/crosslib/` → 19 issues before, clean after).
    #
    # The count must BIND to the analyze command: the non-zero issue/error
    # count has to sit on the analyze line or on the line immediately after it.
    # Three independent greps over all added lines let a clean analyze pass on
    # an unrelated count later in the log (a "Closed 3 issues" tally beside a
    # clean `No issues found!` result) — bind them (#coderabbit 16fa88fed5).
    # A clean analyze (`No issues found`, `0 issues`) still never matches: the
    # count is non-zero and adjacent to the command, so the singular form
    # ("1 issue found") is accepted while the plural is not required.
    ANALYZE_RED=0
    prev_analyze=0
    while IFS= read -r line; do
        if [ "$prev_analyze" -eq 1 ] \
            && printf '%s' "$line" \
                | grep -Eq '(^|[^0-9])([1-9][0-9]*) (issues?|errors?)([^a-z0-9]|$)'; then
            ANALYZE_RED=1
            break
        fi
        if printf '%s' "$line" | grep -Eq '(dart|flutter) analyze([^a-z]|$)'; then
            if printf '%s' "$line" \
                | grep -Eq '(^|[^0-9])([1-9][0-9]*) (issues?|errors?)([^a-z0-9]|$)'; then
                ANALYZE_RED=1
                break
            fi
            prev_analyze=1
        else
            prev_analyze=0
        fi
    done <<< "$ADDED"
    if printf '%s\n' "$ADDED" | grep -q '\*\*RED evidence' && [ "$ANALYZE_RED" -eq 1 ]; then
        RED_FOUND=1
        break
    fi

    # Shape 4 — detection-neutral pure move (#1727). A byte-exact reassembly
    # that changes no behaviour honestly produces no RED in shapes 1-3: there
    # is no failing test (the move is green), no survivor drop (detection
    # neutral: the base and HEAD undetected counts are EQUAL, not base>0 -> 0)
    # and no analyze red (clean). Accept an explicit record that proves the
    # neutrality: a byte-exact reassembly vs pristine, a mutation-detection
    # neutrality whose base and HEAD undetected counts are EQUAL, paired-test
    # green, AND the unchanged-test lock intact. Scoped to neutral, lock-intact,
    # byte-exact reassemblies only — a behaviour change still owes shapes 1-3.
    # The record is evidence, as in shapes 1-3; the lock (no existing test
    # weakened, the changed source's own pair carved out per AGENTS.md rule 9)
    # is what stops a behaviour change smuggling itself in behind it.
    # Shape 4 — evaluated inside the selected record with an affirmative
    # reassembly; never consumes evidence from another cycle (#coderabbit
    # 5114583162/64).
    if [ "$TESTS_LOCKED" -eq 1 ]; then
        if shape4_evidence_ok "$ADDED"; then
            RED_FOUND=1
            break
        fi
        # loose #1725 path — the marker is DISJOINT from #1727's strict block
        # above, so a strict-marker record missing byte-exact/paired-test is NOT
        # rescued here; the `(detection-neutral)` / `(behaviour-preserving)`
        # markers only match the loose form and require equal non-zero base/head
        # counts (no head `0`). Issue #1725.
        if { grep -q -- '\*\*RED evidence (detection-neutral)' <<< "$ADDED" \
              || grep -q -- '\*\*RED evidence (behaviour-preserving)' <<< "$ADDED"; } \
            && grep -Eq -- 'dart run (zuraffa_)?mutation_test' <<< "$ADDED" \
            && grep -Eq -- 'Undetected Mutations: [1-9][0-9]*' <<< "$ADDED" \
            && ! grep -Eq -- '→ base.*→ head|→ head.*→ base' <<< "$ADDED"; then
            # A line carrying BOTH side labels is ambiguous evidence: each
            # side pipeline would select it and extract BOTH counts, making
            # unequal base/head counts compare equal. Reject such a record
            # fail-closed instead (#1726 review). A no-match on either side
            # yields EMPTY evidence (`|| true`), never a `set -e` abort: the
            # gate must keep checking later logs and print its verdict.
            NB="$(
                grep -E -- '→ base[^:]*:' <<< "$ADDED" \
                    | grep -oE -- 'Undetected Mutations: [1-9][0-9]*' \
                    | grep -oE -- '[1-9][0-9]*' | sort -u || true
            )"
            NH="$(
                grep -E -- '→ head[^:]*:' <<< "$ADDED" \
                    | grep -oE -- 'Undetected Mutations: [1-9][0-9]*' \
                    | grep -oE -- '[1-9][0-9]*' | sort -u || true
            )"
            if [ -n "$NB" ] && [ "$NB" = "$NH" ]; then
                RED_FOUND=1
                break
            fi
        fi
    fi
done <<< "$CHANGED_LOGS"

if [ "$RED_FOUND" -ne 1 ]; then
    # Name BOTH accepted shapes, because the marker's parenthetical silently
    # selects one: a record whose evidence is `mutation_test` survivors but whose
    # marker is plain matches neither branch, and this message used to report
    # that as "no RED record was added" — a reader who had just written one read
    # the verdict as a bug in the gate rather than a one-word fix (#993).
    if [ "$TESTS_LOCKED" -eq 1 ]; then
        LOCK_STATE="holds (no existing test was modified, deleted, or renamed)"
    else
        LOCK_STATE="is BROKEN (an existing test was modified, deleted, or renamed), so shapes 2 and 4 are unavailable"
    fi
    echo "tdd_artifact_gate: FAIL — lib/ changed and a cycle-log was touched, but no" >&2
    echo "  acceptable RED record was added to it. A record is one of four shapes:" >&2
    echo "    1. a test failure — the **RED evidence** marker, a 'dart test' or" >&2
    echo "       'flutter test' command, and a line showing it fail: '→ +0 -1'," >&2
    echo "       'Some tests failed', 'FAIL', or 'Error:'." >&2
    echo "    2. a behaviour-preserving RED — the **RED evidence" >&2
    echo "       (behaviour-preserving)** marker, a 'dart run" >&2
    echo "       zuraffa_mutation_test' command (the pre-rename 'mutation_test'" >&2
    echo "       spelling is still accepted), a base 'Undetected Mutations: <N>'" >&2
    echo "       with N > 0, and a HEAD '0 (0.00%)'. The unchanged-test lock $LOCK_STATE." >&2
    echo "    3. an analyze-based RED — the **RED evidence** marker, a 'dart" >&2
    echo "       analyze'/'flutter analyze' command, and a NON-ZERO pre-fix" >&2
    echo "       issue/error count (e.g. '19 issues', '1 issue', '12 errors'). A clean" >&2
    echo "       analyze ('No issues found', '0 issues') is not a red. No" >&2
    echo "       unchanged-test lock: the analyze red is about generated code" >&2
    echo "       compiling, not a weakened test." >&2
    echo "    4. a detection-neutral pure move — under the unchanged-test lock in" >&2
    echo "       two disjoint evidence levels: the strict #1727 form (the" >&2
    echo "       **RED evidence (detection-neutral pure move)** marker, a byte-exact" >&2
    echo "       reassembly vs pristine, a base==HEAD undetected count (equal, not" >&2
    echo "       a drop), a paired-test green ('All tests passed'), AND the" >&2
    echo "       unchanged-test lock intact; or the #1725 loose form (the" >&2
    echo "       **RED evidence (detection-neutral)** or **(behaviour-preserving)**" >&2
    echo "       marker with equal non-zero base/head counts and no head `0`," >&2
    echo "       without the byte-exact/paired-test requirements). The loose" >&2
    echo "       marker is disjoint from the strict one, so a strict-marker record" >&2
    echo "       missing evidence is not rescued by the loose path. A behaviour" >&2
    echo "       change still owes shapes 1-3." >&2
    echo "  The marker's parenthetical SELECTS the shape: mutation-sweep" >&2
    echo "  evidence under the plain marker matches neither shape and reads here" >&2
    echo "  as absent; a zero analyze count is likewise not a red; and a plain" >&2
    echo "  marker (no parenthetical) matches no shape — the parenthetical" >&2
    echo "  selects the shape: '(detection-neutral pure move)' → strict #1727," >&2
    echo "  '(detection-neutral)'/'(behaviour-preserving)' → loose #1725." >&2
    echo "  Touched logs:" >&2
    printf '%s\n' "$CHANGED_LOGS" | sed 's/^/    /' >&2
    exit 1
fi

echo "tdd_artifact_gate: pass — RED record added with the lib/ change"
exit 0