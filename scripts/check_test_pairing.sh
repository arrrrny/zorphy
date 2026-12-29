#!/usr/bin/env bash
# check_test_pairing.sh — the mechanical 1:1 source/test pairing gate
# (AGENTS.md §3.9, issue #1118).
#
# A behavior-bearing hand-written source under a package's `lib/` pairs 1:1
# with its mirrored asserting test:
#
#   zorphy/lib/src/analysis/foo.dart      -> zorphy/test/analysis/foo_test.dart
#   zorphy/lib/validator.dart            -> zorphy/test/validator_test.dart
#   zorphy_migrator/lib/src/cli.dart     -> zorphy_migrator/test/cli_test.dart
#
# i.e. the `lib/` prefix (and a `src/` directly beneath it) is replaced by
# `test/`, and `_test.dart` is appended.
#
# Before this gate the rule was review-enforced only. It is now mechanical for
# NEW/CHANGED sources, over a grandfathered baseline (`test-pairing-baseline.txt`
# at the repo root) that MAY ONLY SHRINK:
#
#   * a changed source that is unpaired (or whose pair has no assertion) fails
#     unless it is listed in the baseline;
#   * a baseline entry that is now paired, or whose source was deleted or is no
#     longer auditable, fails until it is removed from the baseline.
#
# Exempt: generated parts (`*.g.dart`, `*.zorphy.dart`, `*.freezed.dart`,
# `*.zorphy2.dart`), fixtures, and export-only barrels (a file whose code lines
# are only `export`/`library` directives).
#
# A paired test "asserts" when it declares a test (`test(`/`testWidgets(`) and
# contains an expectation (`expect(`/`expectLater(`/`assert(`). The check is structural, over
# the file's text: a vacuous placeholder test fails it.
#
# Usage:
#   bash scripts/check_test_pairing.sh [--base <ref>] [--head <ref>]
#                                      [--all] [--baseline <file>]
#
# `--base` defaults to `origin/master` (falling back to `master`), `--head` to
# HEAD. `--all` audits the whole tree instead of the changed-file set (the
# baseline discipline applies either way).
#
# Exit 0 = pass. Exit 1 = violation(s). Exit 2 = usage/config error.
set -euo pipefail

# The repository under test is the git work tree containing the current
# working directory (CI runs this from the PR checkout; the test runs it with a
# temp repo as cwd). Anchoring to the work-tree root keeps `[ -f "$source" ]`
# and the package globs aligned with the repo-root-relative paths
# `git diff --name-only` reports: from a subdirectory every changed path used
# to miss, so the gate checked 0 sources and passed. The script's own location
# is irrelevant to which tree is gated.
START_DIR="$(pwd)"
ROOT_DIR="$(git -C "$START_DIR" rev-parse --show-toplevel 2>/dev/null || printf '%s' "$START_DIR")"
BASELINE="$ROOT_DIR/test-pairing-baseline.txt"
BASE=""
HEAD="HEAD"
ALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --base) BASE="$2"; shift 2 ;;
        --head) HEAD="$2"; shift 2 ;;
        --all) ALL=1; shift ;;
        --baseline)
            case "$2" in
                /*) BASELINE="$2" ;;
                *) BASELINE="$START_DIR/$2" ;;
            esac
            shift 2
            ;;
        *) echo "check_test_pairing: unknown argument: $1" >&2; exit 2 ;;
    esac
done

cd "$ROOT_DIR"

if [ "$ALL" -eq 0 ] && [ -z "$BASE" ]; then
    if git rev-parse --verify -q origin/master >/dev/null; then
        BASE="origin/master"
    elif git rev-parse --verify -q master >/dev/null; then
        BASE="master"
    else
        echo "check_test_pairing: no --base and no origin/master|master to diff against" >&2
        exit 2
    fi
fi

# The pairing rule is per package: `<pkg>/lib/...` pairs under `<pkg>/test/`.
packages() {
    local dir
    for dir in "$ROOT_DIR"/*/; do
        dir="${dir%/}"
        [ -f "$dir/pubspec.yaml" ] && [ -d "$dir/lib" ] && basename "$dir"
    done
}

is_generated() {
    case "$1" in
        *.g.dart|*.zorphy.dart|*.freezed.dart|*.zorphy2.dart) return 0 ;;
        *) return 1 ;;
    esac
}

is_fixture() {
    case "$1" in
        */fixtures/*|fixtures/*) return 0 ;;
        *) return 1 ;;
    esac
}

# True for an export-only barrel: every code directive is `export`/`library`
# and at least one `export` is present (an empty file is not a barrel).
# Directives are accumulated until `;` so a wrapped export (`export '...'\n
#    hide x;`) still counts, and `//` / `/* ... */` comments are stripped.
is_barrel() {
    awk '
        {
            line = $0; out = ""; i = 1
            while (i <= length(line)) {
                rest = substr(line, i)
                if (inblock) {
                    p = index(rest, "*/")
                    if (p == 0) { i = length(line) + 1 }
                    else { i = i + p + 1; inblock = 0 }
                } else {
                    p = index(rest, "/*")
                    q = index(rest, "//")
                    if (q > 0 && (p == 0 || q < p)) {
                        out = out substr(rest, 1, q - 1)
                        i = length(line) + 1
                    } else if (p > 0) {
                        out = out substr(rest, 1, p - 1)
                        i = i + p + 1
                        inblock = 1
                    } else {
                        out = out rest
                        i = length(line) + 1
                    }
                }
            }
            buf = buf " " out
            while ((semi = index(buf, ";")) > 0) {
                stmt = substr(buf, 1, semi - 1)
                buf = substr(buf, semi + 1)
                sub(/^[[:space:]]+/, "", stmt)
                sub(/[[:space:]]+$/, "", stmt)
                if (stmt == "") continue
                if (stmt ~ /^export[[:space:]]/) exports++
                else if (stmt ~ /^library([[:space:];]|$)/) continue
                else bad = 1
            }
        }
        END {
            sub(/^[[:space:]]+/, "", buf)
            sub(/[[:space:]]+$/, "", buf)
            if (buf != "") bad = 1
            exit ((bad || exports == 0) ? 1 : 0)
        }
    ' "$1"
}

# The mirrored test path for a package-relative source path.
pair_path() {
    local source="$1"
    local pkg="${source%%/*}"
    local rel="${source#*/lib/}"
    case "$rel" in
        src/*) rel="${rel#src/}" ;;
    esac
    printf '%s/test/%s_test.dart' "$pkg" "${rel%.dart}"
}

# Structural assertion check: a test declaration AND an expectation.
asserts() {
    local test_file="$1"
    [ -s "$test_file" ] || return 1
    grep -Eq '(^|[^A-Za-z0-9_$])(test|testWidgets)[[:space:]]*\(' "$test_file" \
        || return 1
    grep -Eq '(^|[^A-Za-z0-9_$])(expectLater|expect|assert)[[:space:]]*\(' "$test_file" \
        || return 1
}

# A source the rule owns: a hand-written, non-fixture, non-barrel Dart file
# under a TOP-LEVEL package's `lib/` (never a nested example's).
auditable() {
    local source="$1" pkg
    [ -f "$source" ] || return 1
    pkg="${source%%/*}"
    case "$source" in
        "$pkg"/lib/*.dart) ;;
        *) return 1 ;;
    esac
    [ -d "$ROOT_DIR/$pkg/lib" ] || return 1
    is_generated "$source" && return 1
    is_fixture "$source" && return 1
    is_barrel "$source" && return 1
    return 0
}

paired_asserting() {
    local pair
    pair="$(pair_path "$1")"
    [ -f "$pair" ] && asserts "$pair"
}

# Baseline entries in file order (comments and blanks skipped). Plain reads
# instead of an associative array: stock macOS ships bash 3.2, where
# `declare -A` does not exist and an empty-array expansion under `set -u`
# aborts.
baseline_entries() {
    [ -f "$BASELINE" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [ -z "$line" ] && continue
        case "$line" in \#*) continue ;; esac
        printf '%s\n' "$line"
    done < "$BASELINE"
}

# Exact-line membership, in bash itself: a `grep -q` pipeline would exit early
# and trip `pipefail` through the writer's SIGPIPE even on a match.
in_baseline() {
    local entries
    entries="$(baseline_entries)"
    case $'\n'"$entries"$'\n' in
        *$'\n'"$1"$'\n'*) return 0 ;;
        *) return 1 ;;
    esac
}

# The number of real entries in a baseline file (comments and blanks skipped).
baseline_count() {
    grep -v '^[[:space:]]*#' "$1" 2>/dev/null | grep -c . || true
}

VIOLATIONS=()
violation() { VIOLATIONS+=("$1"); }

CHECKED=0

if [ "$ALL" -eq 1 ]; then
    for pkg in $(packages); do
        while IFS= read -r source; do
            auditable "$source" || continue
            CHECKED=$((CHECKED + 1))
            if paired_asserting "$source"; then
                continue
            fi
            in_baseline "$source" && continue
            violation "unpaired source: $source (expected $(pair_path "$source"))"
        done < <(find "$pkg/lib" -name '*.dart' -type f | sort)
    done
else
    MERGE_BASE="$(git merge-base "$BASE" "$HEAD")" \
        || { echo "check_test_pairing: cannot resolve merge base of $BASE and $HEAD" >&2; exit 2; }
    while IFS= read -r source; do
        [ -n "$source" ] || continue
        auditable "$source" || continue
        CHECKED=$((CHECKED + 1))
        if paired_asserting "$source"; then
            continue
        fi
        if in_baseline "$source"; then
            if git cat-file -e "$MERGE_BASE:$source" 2>/dev/null; then
                # A source that existed at the merge base and is STILL grandfathered
                # while being changed must be un-grandfathered by this PR: AGENTS.md
                # §3.9 — the PR that touches an unpaired source is the one that
                # un-grandfathers it (add the pair and drop the baseline entry).
                # Skipping it here let a modified grandfathered file dodge the rule.
                violation "modified source is still grandfathered and unpaired: $source — un-grandfather it (add the pair $(pair_path "$source") and remove the baseline entry, or revert the change to it)"
            fi
            # A NEW file grandfathered in the baseline (e.g. a split part) is fine.
            continue
        fi
        violation "unpaired source: $source (expected $(pair_path "$source"))"
    done < <(git diff --name-only "$MERGE_BASE" "$HEAD")
fi

# The baseline only shrinks: every entry must still name an unpaired,
# auditable source that exists. A paired entry, a deleted source, or one the
# rule no longer owns is a stale allowance that must be removed.
while IFS= read -r entry; do
    if [ ! -f "$entry" ]; then
        violation "stale baseline entry (source does not exist): $entry"
        continue
    fi
    if ! auditable "$entry"; then
        violation "stale baseline entry (no longer an auditable source): $entry"
        continue
    fi
    if paired_asserting "$entry"; then
        violation "stale baseline entry (source is now paired): $entry"
    fi
done < <(baseline_entries)

# The baseline may only shrink as a SET: no entry may be gained for a file
# that existed at the merge base (a 1-for-1 swap of one unpaired file for
# another would pass a cardinality check but is exactly the growth this
# forbids). A brand-new file may be grandfathered (a split part), so the
# set-subset is applied to existing sources: every baseline entry that is new
# relative to the merge base must name a file that did not exist there.
# comm -23 HEAD BASE prints the entries only in HEAD (the candidate growths).
if [ "$ALL" -eq 0 ]; then
    BASELINE_REL="${BASELINE#"$ROOT_DIR"/}"
    if [ "$BASELINE_REL" != "$BASELINE" ]; then
        BASE_ENTRIES_SORTED="$(
            git show "$MERGE_BASE:$BASELINE_REL" 2>/dev/null \
            | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$' | sort -u || true
        )"
        HEAD_ONLY_SORTED="$(baseline_entries | sort -u)"
        NEW_ENTRIES="$(
            comm -23 <(printf '%s\n' "$HEAD_ONLY_SORTED") <(printf '%s\n' "$BASE_ENTRIES_SORTED") 2>/dev/null || true
        )"
        while IFS= read -r entry; do
            [ -n "$entry" ] || continue
            if git cat-file -e "$MERGE_BASE:$entry" 2>/dev/null; then
                violation "baseline gained an entry for an existing source (it may only shrink, no swaps): $entry"
            fi
        done <<< "$NEW_ENTRIES"
    fi
fi

if [ "${#VIOLATIONS[@]}" -gt 0 ]; then
    echo "check_test_pairing: FAIL — $CHECKED source(s) checked, ${#VIOLATIONS[@]} violation(s):" >&2
    for item in "${VIOLATIONS[@]}"; do
        echo "  $item" >&2
    done
    echo "" >&2
    echo "Add the paired asserting test (AGENTS.md §3.9), or remove the stale entry from" >&2
    echo "$BASELINE." >&2
    exit 1
fi

echo "check_test_pairing: OK — $CHECKED source(s) checked, baseline is clean and shrank-only."
