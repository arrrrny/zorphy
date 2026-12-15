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
# contains an expectation (`expect(`/`assert(`). The check is structural, over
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

# The repository under test is the current working directory (CI runs this from
# the PR checkout; the test runs it with a temp repo as cwd). The script's own
# location is irrelevant to which tree is gated.
ROOT_DIR="$(pwd)"
BASELINE="$ROOT_DIR/test-pairing-baseline.txt"
BASE=""
HEAD="HEAD"
ALL=0

while [ $# -gt 0 ]; do
    case "$1" in
        --base) BASE="$2"; shift 2 ;;
        --head) HEAD="$2"; shift 2 ;;
        --all) ALL=1; shift ;;
        --baseline) BASELINE="$2"; shift 2 ;;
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

# True for an export-only barrel: every code line is `export`/`library` and at
# least one `export` is present (an empty file is not a barrel).
is_barrel() {
    awk '
        { line = $0; sub(/^[[:space:]]+/, "", line) }
        line == "" { next }
        line ~ /^\/\// { next }
        line ~ /^export[[:space:]]/ { exports++; next }
        line ~ /^library([[:space:];]|$)/ { next }
        { bad = 1; exit }
        END { exit ((bad || exports == 0) ? 1 : 0) }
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
    grep -Eq '(^|[^A-Za-z0-9_$])(expect|assert)[[:space:]]*\(' "$test_file" \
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

declare -A IN_BASELINE=()
BASELINE_ORDER=()
if [ -f "$BASELINE" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        line="${line%$'\r'}"
        [ -z "$line" ] && continue
        case "$line" in \#*) continue ;; esac
        IN_BASELINE["$line"]=1
        BASELINE_ORDER+=("$line")
    done < "$BASELINE"
fi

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
            [ -n "${IN_BASELINE[$source]:-}" ] && continue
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
        [ -n "${IN_BASELINE[$source]:-}" ] && continue
        violation "unpaired source: $source (expected $(pair_path "$source"))"
    done < <(git diff --name-only "$MERGE_BASE" "$HEAD")
fi

# The baseline only shrinks: every entry must still name an unpaired,
# auditable source that exists. A paired entry, a deleted source, or one the
# rule no longer owns is a stale allowance that must be removed.
for entry in "${BASELINE_ORDER[@]}"; do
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
done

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
