#!/bin/bash
# Regression test for #1569: a release commit must stage only the explicit
# release-touched paths and abort (non-zero) on any other dirty/untracked file
# — never `git add .`.
#
# The helper lives inside the linear scripts/publish.sh, which runs a full
# release when sourced/executed, so this test EXTRACTS the real
# stage_release_paths function text (sed) and evals it against a throwaway git
# repo. That exercises the actual shipped code without running a release.
#
# Run: bash scripts/publish_staging_test.sh   (exit 0 = pass, non-zero = fail)
#
# On the unfixed tree this fails (RED): a blanket `git add .` is still present
# and the helper does not exist yet. After the fix it passes (GREEN).

set -u

PUBLISH_SH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/publish.sh"
FAILURES=0
pass() { echo "  ok: $1"; }
fail() { echo "  FAIL: $1" >&2; FAILURES=$((FAILURES + 1)); }

TMPDIRS=()
cleanup() { for d in ${TMPDIRS[@]+"${TMPDIRS[@]}"}; do [ -n "$d" ] && rm -rf "$d"; done; }
trap cleanup EXIT

new_repo() {
    local d
    d="$(mktemp -d "${TMPDIR:-/tmp}/publish-staging-test.XXXXXX")"
    TMPDIRS+=("$d")
    (
        cd "$d" || exit 1
        git init -q
        git config user.email test@example.com
        git config user.name test
        mkdir -p zorphy/lib/src zorphy/test/release \
                 zorphy_migrator/lib/src zorphy_annotation \
                 website/src/content/docs/guides
        printf 'base\n' > CHANGELOG.md
        printf 'base\n' > README.md
        printf 'base\n' > zorphy/README.md
        printf 'base\n' > zorphy_annotation/README.md
        printf 'base\n' > zorphy_migrator/README.md
        printf 'base\n' > website/src/content/docs/guides/intro.md
        printf 'version: 0.0.1\n' > zorphy/pubspec.yaml
        printf 'version: 0.0.1\n' > zorphy_annotation/pubspec.yaml
        printf 'version: 0.0.1\n' > zorphy_migrator/pubspec.yaml
        printf "const String packageVersion = '0.0.1';\n" > zorphy/lib/src/version.dart
        printf "const String packageVersion = '0.0.1';\n" > zorphy_migrator/lib/src/version.dart
        printf 'v0\n' > zorphy/CHANGELOG.md
        printf 'v0\n' > zorphy_annotation/CHANGELOG.md
        printf 'v0\n' > zorphy_migrator/CHANGELOG.md
        printf 'v0\n' > zorphy/test/release/dependency_constraints_unchanged_test.dart
        printf 'v0\n' > zorphy/api.txt
        git add -A
        git commit -qm baseline
    )
    printf '%s\n' "$d"
}

staged() { git -C "$1" diff --cached --name-only; }

# The explicit release-touched paths for the release commit (mirrors the list
# scripts/publish.sh passes to stage_release_paths).
EXPLICIT=(
    "CHANGELOG.md"
    "README.md"
    "zorphy/README.md"
    "zorphy_annotation/README.md"
    "zorphy_migrator/README.md"
    "website/src/content/docs/guides/intro.md"
    "zorphy_annotation/pubspec.yaml"
    "zorphy_annotation/CHANGELOG.md"
    "zorphy/pubspec.yaml"
    "zorphy/lib/src/version.dart"
    "zorphy/CHANGELOG.md"
    "zorphy_migrator/pubspec.yaml"
    "zorphy_migrator/lib/src/version.dart"
    "zorphy_migrator/CHANGELOG.md"
    "zorphy/test/release/dependency_constraints_unchanged_test.dart"
)

echo "== #1569 static: scripts/publish.sh must not stage with a blanket git add =="
# Any non-comment line staging a blanket pathspec (add . / add -A / add -u) is
# the bug. The helper's own `git add -- <path>` is explicit and must NOT match.
if grep -vE '^[[:space:]]*#' "$PUBLISH_SH" \
   | grep -qE 'add[[:space:]]+\.([[:space:]]|$)|add[[:space:]]+-[AaUu]?([[:space:]]|$)'; then
    fail "publish.sh still stages with a blanket git add . / add -A / add -u"
else
    pass "no blanket git add . / add -A / add -u in publish.sh"
fi

echo "== #1569 static: both commit call sites pass a path array =="
# The release commit and the post-publish lock-refresh commit must each call
# stage_release_paths with an explicit path array. A bare helper name, a missing
# second invocation, or a single array argument must all fail (the old test
# matched the bare name only — blind to a missing/second/bare call site).
array_call_sites() {
    grep -vE '^[[:space:]]*#' "$1" | grep -cE 'stage_release_paths.*\[@\]' || true
}
sites="$(array_call_sites "$PUBLISH_SH")"
if [ "$sites" -eq 2 ] \
   && grep -qE 'stage_release_paths.*\$\{RELEASE_PATHS\[@\]\}' "$PUBLISH_SH" \
   && grep -qE 'stage_release_paths.*\$\{POST_PUBLISH_PATHS\[@\]\}' "$PUBLISH_SH"; then
    pass "both call sites (release + post-publish) stage via a path array"
else
    fail "expected 2 stage_release_paths path-array call sites (RELEASE_PATHS + POST_PUBLISH_PATHS), found $sites"
fi

# Self-check: the detector is not vacuous — reject a single-site file and a
# bare-name-only file, the two blind spots of the old name-only grep.
SELF="$(mktemp -d "${TMPDIR:-/tmp}/publish-staging-test.XXXXXX")"
printf '%s\n' 'stage_release_paths "$REPO_ROOT" "${RELEASE_PATHS[@]}"' > "$SELF/one.sh"
if [ "$(array_call_sites "$SELF/one.sh")" -ne 2 ]; then
    pass "detector rejects a single call site"
else
    fail "detector did not reject a single call site (vacuous check)"
fi
printf '%s\n' 'stage_release_paths "$REPO_ROOT"' 'stage_release_paths "$REPO_ROOT"' > "$SELF/bare.sh"
if [ "$(array_call_sites "$SELF/bare.sh")" -ne 2 ]; then
    pass "detector rejects bare-name-only calls (no path array)"
else
    fail "detector did not reject bare-name calls (vacuous check)"
fi
rm -rf "$SELF"

echo "== #1569 static: post-publish lock refresh covers the migrator example lock =="
# publish_after_indexing rewrites zorphy_migrator/example/pubspec.lock (example
# resolution is on); it must be copied from the enforced tree AND accepted by
# the post-publish path list, or stage_release_paths aborts after all three
# packages published, before the lock commit/push/tags.
if grep -qE 'for pkg in .*zorphy_migrator/example' "$PUBLISH_SH" \
   && grep -qE '"zorphy_migrator/example/pubspec\.lock"' "$PUBLISH_SH"; then
    pass "copy loop + POST_PUBLISH_PATHS include zorphy_migrator/example/pubspec.lock"
else
    fail "zorphy_migrator/example/pubspec.lock missing from copy loop or POST_PUBLISH_PATHS"
fi

echo "== #1569 behavioral: stage_release_paths on a throwaway repo =="
# Load the real helper from publish.sh without running the release.
HELPER_SRC="$(sed -n '/^stage_release_paths()/,/^}/p' "$PUBLISH_SH")"
if [ -z "$HELPER_SRC" ]; then
    fail "stage_release_paths() not found in publish.sh (fix not present) — RED"
else
    eval "$HELPER_SRC"
    pass "extracted the real stage_release_paths helper"

    # 1. Aborts on an unexpected UNTRACKED file; stages nothing.
    d="$(new_repo)"
    printf 'release\n' > "$d/zorphy/pubspec.yaml"      # explicit, modified
    printf 'scratch\n' > "$d/scratch-untracked.txt"    # unexpected, untracked
    if stage_release_paths "$d" "${EXPLICIT[@]}" 2>/dev/null; then
        fail "expected abort on unexpected untracked file"
    else
        pass "aborts on unexpected untracked file"
    fi
    if staged "$d" | grep -q 'scratch-untracked.txt'; then
        fail "unexpected untracked file was staged"
    else
        pass "unexpected untracked file NOT staged"
    fi
    if [ -n "$(staged "$d")" ]; then
        fail "nothing should be staged when aborting, got: $(staged "$d")"
    else
        pass "nothing staged when aborting"
    fi

    # 2. Aborts on an unexpected MODIFIED tracked file.
    d="$(new_repo)"
    printf 'release\n' > "$d/README.md"                 # explicit, modified
    printf 'base\n' > "$d/zorphy/api.txt"
    git -C "$d" add zorphy/api.txt && git -C "$d" commit -qm api
    printf 'oops\n' > "$d/zorphy/api.txt"               # modified, not explicit
    if stage_release_paths "$d" "${EXPLICIT[@]}" 2>/dev/null; then
        fail "expected abort on unexpected modified tracked file"
    else
        pass "aborts on unexpected modified tracked file"
    fi
    if staged "$d" | grep -q 'zorphy/api.txt'; then
        fail "unexpected modified file was staged"
    else
        pass "unexpected modified file NOT staged"
    fi

    # 3. Happy path: only explicit files staged, exit 0.
    d="$(new_repo)"
    printf 'release\n' > "$d/zorphy/pubspec.yaml"
    printf 'release\n' > "$d/CHANGELOG.md"
    if stage_release_paths "$d" "${EXPLICIT[@]}" 2>/dev/null; then
        pass "stages cleanly when only explicit paths changed"
    else
        fail "unexpected abort on clean release"
    fi
    staged_list="$(staged "$d")"
    unexpected_staged="$(printf '%s\n' "$staged_list" | grep -vxF -f <(printf '%s\n' "${EXPLICIT[@]}") || true)"
    if [ -n "$unexpected_staged" ]; then
        fail "staged a file outside the explicit list: $unexpected_staged"
    else
        pass "staged only explicit paths"
    fi
    if printf '%s\n' "$staged_list" | grep -qx 'zorphy/pubspec.yaml' \
       && printf '%s\n' "$staged_list" | grep -qx 'CHANGELOG.md'; then
        pass "explicit modified files staged"
    else
        fail "explicit modified files not all staged: $staged_list"
    fi

    # 4. Non-existent explicit paths are skipped, not fatal.
    d="$(new_repo)"
    printf 'release\n' > "$d/zorphy/pubspec.yaml"
    if stage_release_paths "$d" "zorphy/pubspec.yaml" "does/not/exist.yaml" 2>/dev/null; then
        pass "skips non-existent explicit paths"
    else
        fail "non-existent explicit path caused abort"
    fi

    # 5. A failing `git status` must abort (never read as "clean" and stage).
    #    #1569 follow-up: gate the status exit code before filtering.
    d="$(mktemp -d "${TMPDIR:-/tmp}/publish-staging-test.XXXXXX")"
    TMPDIRS+=("$d")
    mkdir -p "$d/zorphy"
    printf 'release\n' > "$d/zorphy/pubspec.yaml"
    # $d is not a git repo, so `git status` fails (exit 128); the helper must
    # abort and stage nothing rather than treating the error as clean.
    if stage_release_paths "$d" "${EXPLICIT[@]}" 2>/dev/null; then
        fail "expected abort when git status fails (not a git repo)"
    else
        pass "aborts when git status fails"
    fi
    if [ -n "$(git -C "$d" diff --cached --name-only 2>/dev/null)" ]; then
        fail "staged something when git status failed"
    else
        pass "nothing staged when git status failed"
    fi
fi

echo
if [ "$FAILURES" -ne 0 ]; then
    echo "FAILED: $FAILURES check(s)" >&2
    exit 1
fi
echo "PASSED: all #1569 staging-guard checks green"
exit 0
