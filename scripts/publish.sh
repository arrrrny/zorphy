#!/bin/bash

# Monorepo publish script for zorphy
# Updates versions, CHANGELOGs, publishes directly to pub.dev, then tags and pushes.
# Usage: ./scripts/publish.sh <version> [description] [--dry-run]
#
# --dry-run prints every step the release would take and executes none of it:
# no file is rewritten or removed, and nothing is committed, pushed, tagged or
# published. Every side effect in this script goes through `run` below.

# Stage exactly the explicit release-touched paths and abort if the worktree
# carries any other dirty/untracked file, so a release commit can never sweep
# in scratch or local changes (issue #1569: never a blanket worktree add).
# Usage: stage_release_paths <repo> <path>...
stage_release_paths() {
    local repo="${1:-.}"
    shift
    local -a paths=("$@")
    local -a existing=()
    local p unexpected status_out status_rc=0
    for p in "${paths[@]}"; do
        [ -e "$repo/$p" ] && existing+=("$p")
    done
    # Capture the status output separately and gate on its exit status BEFORE
    # filtering: a failing `git status` must abort, never be read as "clean"
    # (which would stage anyway). #1569 follow-up: fail closed on status errors.
    status_out="$(git -C "$repo" status --porcelain --untracked-files=all)" || status_rc=$?
    if [ "$status_rc" -ne 0 ]; then
        echo "❌ Aborting release commit: git status failed (exit $status_rc):" >&2
        git -C "$repo" status --porcelain --untracked-files=all >&2 || true
        return 1
    fi
    unexpected="$(printf '%s\n' "$status_out" | cut -c4- | grep -vxF -f <(for e in "${existing[@]}"; do echo "$e"; done) | grep -v '^$' || true)"
    if [ -n "$unexpected" ]; then
        echo "❌ Aborting release commit: unexpected dirty/untracked files:" >&2
        echo "$unexpected" | sed 's/^/   /' >&2
        echo "   A release commit may only carry the explicit release-touched paths." >&2
        echo "   Commit or stash them deliberately first (issue #1569)." >&2
        return 1
    fi
    for p in "${existing[@]}"; do
        git -C "$repo" add -- "$p"
    done
}

set -e

# Every temp path this script mints is registered here and removed on exit,
# including an abort under `set -e`: a failed release gate must not leave a full
# clone behind in /tmp (issue #1111). INT/TERM re-raise through `exit` so the
# EXIT trap still runs.
TMP_PATHS=()
cleanup_tmp_paths() {
    local p
    for p in "${TMP_PATHS[@]}"; do
        if [ -n "$p" ]; then rm -rf "$p"; fi
    done
}
trap cleanup_tmp_paths EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# Get script directory and navigate to monorepo root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
cd "$REPO_ROOT"

usage() {
    echo "Usage: $0 <version> [description] [--dry-run] [--tag-prefix <prefix>]"
}

# The first non-flag argument is the version and the second is the description.
# --dry-run is accepted in any position so it can never be read as the description.
# --tag-prefix is a FLAG, not an environment variable, on purpose: this script
# runs `dart test test/release/` inside its own gate, and that suite invokes
# `publish.sh` again. An exported TAG_PREFIX would leak into those nested runs
# and change the tag they print/assert.
DRY_RUN=false
VERSION=""
DESCRIPTION=""
TAG_PREFIX="v"
while [ $# -gt 0 ]; do
    case "$1" in
        --dry-run) DRY_RUN=true; shift ;;
        --tag-prefix)
            if [ $# -lt 2 ]; then
                echo "❌ --tag-prefix needs a value (use '' for none)"; usage; exit 1
            fi
            TAG_PREFIX="$2"; shift 2 ;;
        --tag-prefix=*) TAG_PREFIX="${1#*=}"; shift ;;
        -*) echo "❌ Unknown option: $1"; usage; exit 1 ;;
        *)
            if [ -z "$VERSION" ]; then
                VERSION="$1"
            elif [ -z "$DESCRIPTION" ]; then
                DESCRIPTION="$1"
            else
                echo "❌ Unexpected argument: $1"; usage; exit 1
            fi
            shift
            ;;
    esac
done

if [ -z "$VERSION" ]; then
    echo "❌ Error: Version is required."
    usage
    exit 1
fi

# Validate version format (supporting optional SemVer prerelease like -dev.N, -rc.1, etc.)
if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "❌ Invalid version format. Expected format: X.Y.Z or X.Y.Z-prerelease (e.g., 3.0.0-dev.2)"
    exit 1
fi

DESCRIPTION="${DESCRIPTION:-Release $VERSION}"
DATE=$(date +%Y-%m-%d)

# Prefix of the release tag (and of the GitHub release that hangs off it).
# `v` by default, matching every historical tag in this repo; --tag-prefix ""
# cuts a bare `<version>` tag instead. The two per-package tags keep their
# `annotation-v` / `migrator-v` prefixes regardless — only the release tag
# follows this.
RELEASE_TAG="${TAG_PREFIX}$VERSION"

# sip_cli runs the monorepo tasks declared in scripts.yaml. A real release
# needs it; a --dry-run only prints the delegated commands, so it works
# without it. The root dev dependency is `sip_cli` (pubspec.yaml), installed
# globally with `dart pub global activate sip_cli`.
require_sip() {
    command -v sip >/dev/null 2>&1 || {
        echo "❌ sip_cli is required for this step: dart pub global activate sip_cli" >&2
        exit 1
    }
}

# Runs a command, or under --dry-run only reports it.
run() {
    if $DRY_RUN; then
        echo "  [dry-run] $*"
    else
        "$@"
    fi
}

# The per-release snapshot that pins the internal `zorphy_annotation`
# constraint as an exact string. It advances with the constraint raise in the
# release commit (issue #1226).
CONSTRAINT_SNAPSHOT="zorphy/test/release/dependency_constraints_unchanged_test.dart"

# Every file whose install snippet advertises the version being released.
# 3.0.1 reached pub.dev while every README still advertised ^3.0.0, so the
# package's own landing page pointed consumers at a three-releases-old line.
# README text has no resolvability constraint, so it moves with the release
# commit.
README_VERSION_FILES=(
    "README.md"
    "zorphy/README.md"
    "zorphy_annotation/README.md"
    "zorphy_migrator/README.md"
    "website/src/content/docs/guides/intro.md"
)

# The `owner/name` slug of the GitHub repository this checkout came from, or an
# empty string when origin is not on github.com. `gh` is told this explicitly
# wherever it runs inside the gate's `file://` clone, which has no GitHub remote
# of its own.
github_repo_slug() {
    local url=""
    url="$(git -C "$REPO_ROOT" config --get remote.origin.url 2>/dev/null || true)"
    case "$url" in
        git@github.com:*) printf '%s' "${url#git@github.com:}" | sed 's/\.git$//' ;;
        ssh://git@github.com/*) printf '%s' "${url#ssh://git@github.com/}" | sed 's/\.git$//' ;;
        https://github.com/*) printf '%s' "${url#https://github.com/}" | sed 's/\.git$//' ;;
        *) printf '%s' "" ;;
    esac
}

# Points every install snippet at ^$VERSION. Only a line that IS a
# `<package>: ^<version>` dependency line is rewritten, so prose and unrelated
# keys are untouched. Files that do not exist in the tree are skipped — the
# release tests build minimal layouts that carry only some of them.
sync_readme_versions() {
    local root="$1"
    local file
    for file in "${README_VERSION_FILES[@]}"; do
        if [ ! -f "$root/$file" ]; then
            continue
        fi
        safe_sed "s/^\([[:space:]]*zorphy_annotation: \)\^[^[:space:]]*/\1^$VERSION/" "$root/$file"
        safe_sed "s/^\([[:space:]]*zorphy_migrator: \)\^[^[:space:]]*/\1^$VERSION/" "$root/$file"
        safe_sed "s/^\([[:space:]]*zorphy: \)\^[^[:space:]]*/\1^$VERSION/" "$root/$file"
    done
}

# The changelog section for one version, used as the GitHub release body.
# Prints nothing when the version has no section.
changelog_notes() {
    local version="$1"
    awk -v ver="$version" '
        $0 ~ "^## \\[" ver "\\]" { capture = 1; next }
        capture && /^## \[/ { exit }
        capture { print }
    ' "$REPO_ROOT/zorphy/CHANGELOG.md"
}

# Creates the GitHub release for the version just tagged. A release is part of
# the release: v3.0.0 was tagged by hand and 3.0.1 shipped to pub.dev with no
# tag and no GitHub release at all, so "did the release actually happen" had to
# be reconstructed from pub.dev. Idempotent — a re-run reports the existing
# release instead of failing after the tag is already pushed.
create_github_release() {
    local tag="$RELEASE_TAG"
    local extra_flags=()

    # A prerelease must not be marked as the repository's "latest" release.
    if [[ "$VERSION" == *-* ]]; then
        extra_flags+=(--prerelease)
    fi

    echo "📣 Creating GitHub release $tag..."
    if $DRY_RUN; then
        echo "  [dry-run] gh release create $tag --title $tag --notes <changelog section for $VERSION>"
        return
    fi
    if ! command -v gh &> /dev/null; then
        echo "  ⚠️ gh CLI not found — skipping the GitHub release for $tag (the tag is pushed)"
        return
    fi
    if gh release view "$tag" > /dev/null 2>&1; then
        echo "  ✓ GitHub release $tag already exists"
        return
    fi

    local notes
    notes="$(changelog_notes "$VERSION")"
    if [ -z "$notes" ]; then
        notes="$DESCRIPTION"
    fi

    printf '%s\n' "$notes" | gh release create "$tag" \
        --title "$tag" \
        --notes-file - \
        "${extra_flags[@]}" \
        || echo "  ⚠️ Could not create GitHub release $tag"
}

# Pre-publish gate (issue #325, split from the old monolithic release gate):
# run the satisfiability checks against a pristine clone of the release commit
# BEFORE anything is published or pushed. A maintainer machine never proves the
# release — local locks, a gitignored pubspec_overrides.yaml and local package
# resolution all differ from CI's pristine checkout, and 3.0.0-dev.4 shipped
# base-red exactly that way.
#
# It MUST NOT run `dart pub get --enforce-lockfile` here (issue #325): the new
# version does not exist on pub.dev yet, so an enforce-lockfile step against it
# is unresolvable pre-publish, forever. The lockfile gate moves to
# `post_publish_verify`, which runs after the new version is published. Here we
# only prove the constraints are *satisfiable*: a resolve-allowed
# `dart pub get` per package (internal deps resolved from the pristine clone
# via a throwaway override) plus a check that the internal constraints NAME
# the version being released (issue #1226). The release commit already carries
# that `^<version>` pin (step 4b), so the gate validates exactly the artifact
# about to be published. Any failing step aborts the whole release (set -e),
# naming it.
pre_publish_gate() {
    echo "🧪 Running pre-publish gate (constraint satisfiability)…"

    local check_dir
    if $DRY_RUN; then
        check_dir="<pristine-clone>"
    else
        check_dir="$(mktemp -d "${TMPDIR:-/tmp}/zorphy-release-check.XXXXXX")"
        TMP_PATHS+=("$check_dir")
    fi

    # A pristine clone of the release commit — exactly what CI checks out.
    # Full history (no --depth 1): the stacked-PR orphan sweep below runs
    # `git merge-base --is-ancestor` against master, which a depth-1 clone
    # cannot satisfy — it would report every healthy PR as orphaned and block
    # the release (issue #322).
    # Clone from the REMOTE when this checkout has one. `git clone
    # file://$REPO_ROOT` materializes the working copy's LOCAL branches, so the
    # clone's `origin/master` inherits a stale local `master` — measured on
    # zorphy, the local branch sat 169 commits behind and the orphan sweep
    # reported 26 healthy merges as lost content. The file:// form stays as the
    # offline fallback.
    # The clone must have the release commit as HEAD, so it comes from this
    # working copy — but that makes its `origin/master` inherit this checkout's
    # LOCAL `master`, which can be far behind. Measured on zorphy: 169 commits
    # behind, and the orphan sweep reported 26 healthy merges as lost content.
    # Keep the local clone, then refresh the one ref the ancestry checks read
    # from the real remote.
    run git clone "file://$REPO_ROOT" "$check_dir"
    clone_remote="$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null || true)"
    if [ -n "$clone_remote" ]; then
        run git -C "$check_dir" fetch --quiet "$clone_remote" \
            "+refs/heads/master:refs/remotes/origin/master" || true
    fi

    # 1. Internal constraints must NAME the version being released (the floor
    #    equals it): the published artifact's floor can never be older than the
    #    annotation APIs its generated code uses (issue #1226). The release
    #    commit raised them in step 4b; this validates the artifact about to be
    #    published. The helper strips the `^` prefix before extracting the
    #    base, so a caret constraint like ^3.0.0-dev.5 does not fail against a
    #    bare 3.0.0.
    echo "  == internal-constraint admission check"
    run bash -c "cd '$check_dir' && bash scripts/check_internal_constraints.sh '$VERSION'"

    # 2. Version sync across the 3 packages. The release commit already raised
    #    the internal constraint to ^<version> (step 4b); this THROWAWAY
    #    rewrite is a no-op kept so the clone is in the post-publish shape even
    #    if the committed line was not raised, and the strict
    #    check_version_sync.sh contract (#314) always sees it. The snapshot
    #    advance keeps the clone self-consistent with the rewrite. The clone is
    #    discarded.
    run bash -c "cd '$check_dir' && for p in zorphy zorphy_migrator; do perl -0777 -i -pe 's/zorphy_annotation: .*/zorphy_annotation: ^$VERSION/' \"\$p/pubspec.yaml\"; done"
    # The rewritten constraint makes this clone the POST-publish shape, so the
    # per-release constraint snapshot must advance with it — the same move
    # `post_publish_verify` applies to the real tree. Without it, step 5's
    # `dart test test/release/` fails here, in the gate, on a tree the release
    # never commits: the snapshot pins `^<prev>` while the clone already reads
    # `^<version>`. Nothing here is committed; the clone is discarded.
    safe_sed "s/'zorphy_annotation': '[^']*'/'zorphy_annotation': '^$VERSION'/" \
        "$check_dir/$CONSTRAINT_SNAPSHOT"
    echo "  == check_version_sync.sh"
    run bash -c "cd '$check_dir' && bash scripts/check_version_sync.sh"

    # 3. Resolve-allowed `dart pub get` per package — proves the EXTERNAL
    #    constraints are satisfiable against *published* versions. The one
    #    dependency that cannot resolve against pub.dev yet is the internal
    #    zorphy_annotation at the new version, so a throwaway
    #    pubspec_overrides.yaml points it (and zorphy, for the example) at the
    #    pristine clone's local packages. The clone is discarded below, so the
    #    override never reaches the release commit. The per-package loop is
    #    `sip run pub get` (scripts.yaml); it is resolve-allowed here, never
    #    an enforced lock (issue #325).
    echo "  == dart pub get (resolve-allowed, internal deps overridden locally)"
    run bash -c "printf 'dependency_overrides:\n  zorphy_annotation:\n    path: ../zorphy_annotation\n' > '$check_dir/zorphy/pubspec_overrides.yaml'"
    run bash -c "printf 'dependency_overrides:\n  zorphy_annotation:\n    path: ../zorphy_annotation\n' > '$check_dir/zorphy_migrator/pubspec_overrides.yaml'"
    run bash -c "printf 'dependency_overrides:\n  zorphy:\n    path: ..\n  zorphy_annotation:\n    path: ../../zorphy_annotation\n' > '$check_dir/zorphy/example/pubspec_overrides.yaml'"
    if ! $DRY_RUN; then require_sip; fi
    echo "  == sip run pub get (all packages)"
    run bash -c "cd '$check_dir' && sip run pub get --bail"

    # 3b. Verify the annotation and migrator API goldens before upload (#1759).
    #     Neither embeds a `zorphy_annotation: ^<ver>` header, so drift here is
    #     always real stale public API surface rather than the pending release
    #     bump. Checking pre-publish stops a stale golden from shipping.
    echo "  == verify api.txt (zorphy_annotation, zorphy_migrator)"
    run bash -c "cd '$check_dir/zorphy_annotation' && tool/api_summary_regenerate.sh --check"
    run bash -c "cd '$check_dir/zorphy_migrator' && tool/api_summary_regenerate.sh --check"

    # 4. Format from zorphy/ AFTER step 3's `dart pub get`: the resolved package
    #    config pins the package's declared language version (>=3.12 → tall
    #    style). CI's `format` job now builds the same environment by running
    #    `dart pub get` before `dart format` (issue #327), so the gate, CI and
    #    the committed tree all agree on tall style instead of the gate resolving
    #    tall (package config present) while CI fell back to short (none).
    echo "  == dart format (zorphy/)"
    run bash -c "cd '$check_dir' && sip run release format --bail"

    # 5. The release guard test suite.
    echo "  == dart test test/release/"
    run bash -c "cd '$check_dir' && sip run release test --bail"

    # 5a. Downstream compatibility (issue #1045): the candidate
    #     zorphy_annotation must still compile the latest published
    #     zuraffa_core. A base-interface change that breaks it ships a broken
    #     kernel to every consumer, so it aborts the release before anything is
    #     published. The escape hatch (ZORPHY_ALLOW_DOWNSTREAM_BREAK=1 plus a
    #     documented reason) is for an intentional coordinated bump only.
    echo "  == check_downstream_compat.sh"
    run bash -c "cd '$check_dir' && bash scripts/check_downstream_compat.sh"

    # 5b. Internal-module deletion guard (issue #358): a release must not
    #     SILENTLY drop a file under any package's lib/src/ tree. dev.6 deleted
    #     zorphy/lib/src/merge/ with no changelog callout and broke
    #     implementation_imports consumers (MergeMode/MergeOrchestrator) at
    #     compile time. The guard diffs the previous v* tag's lib/src tree
    #     against the release tree and fails on any deletion unless the release
    #     explicitly acknowledges it (ZORPHY_ALLOW_LIB_SRC_DELETIONS=1) and
    #     names the removal + replacement in the changelog.
    echo "  == check_lib_src_tree.sh"
    run bash -c "cd '$check_dir' && bash scripts/check_lib_src_tree.sh"

    # 6. Stacked-PR orphan sweep (issue #315): no merged PR's content may have
    #    evaporated before a release ships. A failing sweep aborts the release,
    #    exactly like any other gate step (set -e). The sweep's inventory comes
    #    from the GitHub API, and it runs inside a `file://` clone that has no
    #    GitHub remote for `gh` to resolve — so the slug is passed explicitly
    #    (gh honours GH_REPO). Without it the sweep fails closed here even
    #    though every merged PR is on master.
    echo "  == sweep_merged_content.sh"
    local sweep_repo
    sweep_repo="$(github_repo_slug)"
    if [ -n "$sweep_repo" ]; then
        run bash -c "cd '$check_dir' && GH_REPO='$sweep_repo' bash scripts/sweep_merged_content.sh"
    else
        echo "  ⚠️ origin is not a github.com remote — the sweep resolves its own repo"
        run bash -c "cd '$check_dir' && bash scripts/sweep_merged_content.sh"
    fi

    if ! $DRY_RUN; then
        rm -rf "$check_dir"
    fi
    echo "✅ Pre-publish gate passed."
}

# Post-publish verification (issue #325): run AFTER `dart pub publish` succeeds
# for all 3 packages — the new version now exists on pub.dev — and BEFORE the
# git tag is considered complete. This is the CI-equivalent lockfile gate that
# the pre-publish phase cannot run: a fresh clone regenerates each lock against
# the now-published version, proves it stable under --enforce-lockfile, bumps
# the internal `zorphy_annotation` constraints to ^<version> when the release
# commit did not already (idempotent since #1226; the bump must precede the
# release guard tests either way — issue #330), runs those
# tests, then carries the EXACT verified locks and bumped files into the
# worktree and commits them together as the release's final base-green commit
# before the tag. This automates exactly what #308 did by hand after 3.0.0-dev.4.
post_publish_verify() {
    echo "🔒 Running post-publish verification (regenerate + enforce locks)…"

    # publish_after_indexing leaves the cwd in the last published package.
    cd "$REPO_ROOT"

    local check_dir
    if $DRY_RUN; then
        check_dir="<pristine-clone>"
    else
        check_dir="$(mktemp -d "${TMPDIR:-/tmp}/zorphy-post-publish.XXXXXX")"
        TMP_PATHS+=("$check_dir")
    fi

    run git clone "file://$REPO_ROOT" "$check_dir"

    local pkg
    # 1. Bump the internal `zorphy_annotation` constraints to ^<version> IN THE
    #    CLONE, BEFORE the locks are regenerated and BEFORE the release tests
    #    run (issue #330). Two snapshots move with that bump:
    #    `dependency_constraints_unchanged_test.dart` pins the constraint
    #    string exactly, so a stale pin fails `dart test test/release/` AFTER
    #    publishing and BEFORE the tag — and `set -e` aborts the release there.
    #    The bump also has to precede the resolution: `^<version>` EXCLUDES the
    #    previously published version the old lock pins, so a lock generated
    #    before the bump is unsatisfiable the moment the bump lands. The bumped
    #    files are carried back with the locks below, so the committed tree is
    #    exactly what passed the gate.
    for pkg in zorphy zorphy_migrator; do
        PERL_PUBSPEC="$check_dir/$pkg/pubspec.yaml"
        run perl -0777 -i -pe 's/zorphy_annotation:\s*\n\s*path:\s*\.\.\/zorphy_annotation/zorphy_annotation: ^/g' "$PERL_PUBSPEC"
        safe_sed "s/zorphy_annotation: .*/zorphy_annotation: ^$VERSION/" "$PERL_PUBSPEC"
        run perl -0777 -i -pe 's/\n\ndependency_overrides:\n(?:[ \t#].*\n)*//s' "$PERL_PUBSPEC"
    done
    safe_sed "s/'zorphy_annotation': '[^']*'/'zorphy_annotation': '^$VERSION'/" \
        "$check_dir/$CONSTRAINT_SNAPSHOT"

    # 2. Regenerate each lock against the now-published version, then prove it
    #    stable under --enforce-lockfile — the exact gate CI runs, now green
    #    because the version exists on pub.dev. "Published" is not "indexed":
    #    pub.dev answers `Successfully uploaded … it may take up-to 10 minutes
    #    before the new version is available`, so the resolve is retried before
    #    it is allowed to abort a release that already shipped its packages.
    #    Both loops are `sip run pub get` (scripts.yaml), which resolves the four
    #    packages in dependency order.
    if ! $DRY_RUN; then require_sip; fi
    local resolve_attempt
    echo "  == sip run pub get (regenerate locks)"
    for resolve_attempt in {1..10}; do
        if $DRY_RUN; then
            run bash -c "cd '$check_dir' && sip run pub get --bail"
            break
        fi
        if (cd "$check_dir" && sip run pub get --bail > /dev/null 2>&1); then
            echo "  ✓ all packages resolved"
            break
        fi
        if [ "$resolve_attempt" -lt 10 ]; then
            echo "  ⏳ Waiting for pub.dev to index v$VERSION (attempt $resolve_attempt/10)..."
            sleep 15
        else
            echo "❌ pub.dev never indexed v$VERSION — the locks cannot be verified"
            exit 1
        fi
    done
    echo "  == sip run pub get --enforce-lockfile"
    run bash -c "cd '$check_dir' && sip run pub get --enforce-lockfile --bail"

    # 2b. Regenerate and verify the public-API goldens against the BUMPED
    #     constraint (issue #807, #1759). `zorphy/api.txt` renders the
    #     zorphy_annotation constraint on every referenced library header, so
    #     leaving ^<prev> in the committed golden makes the guard test redden
    #     the released tree and every subsequent PR. Generate all three
    #     packages in the verified clone — the one whose pubspecs already read
    #     ^<version> — and carry them back with the locks below so the release
    #     commit ships consistent goldens across the whole monorepo.
    echo "  == regenerate + verify api.txt (zorphy_annotation, zorphy, zorphy_migrator)"
    for pkg in zorphy_annotation zorphy zorphy_migrator; do
        run bash -c "cd '$check_dir/$pkg' && dart run api_summary --write"
        run bash -c "cd '$check_dir/$pkg' && tool/api_summary_regenerate.sh --check"
    done

    # 3. Release guard tests against the bumped, regenerated tree.
    echo "  == dart test test/release/"
    run bash -c "cd '$check_dir' && sip run release test --bail"

    # 4. Preserve the locks that JUST PASSED the enforced gate AND the bumped
    #    constraints/snapshot. Copying them (instead of re-resolving /
    #    re-editing in the maintainer worktree) guarantees the committed files
    #    are exactly the ones CI will enforce on the release tip.
    if ! $DRY_RUN; then
        for pkg in zorphy_annotation zorphy zorphy_migrator zorphy/example zorphy_migrator/example; do
            run cp "$check_dir/$pkg/pubspec.lock" "$REPO_ROOT/$pkg/pubspec.lock"
        done
        run cp "$check_dir/zorphy/pubspec.yaml" "$REPO_ROOT/zorphy/pubspec.yaml"
        run cp "$check_dir/zorphy_migrator/pubspec.yaml" "$REPO_ROOT/zorphy_migrator/pubspec.yaml"
        run cp "$check_dir/zorphy_annotation/api.txt" "$REPO_ROOT/zorphy_annotation/api.txt"
        run cp "$check_dir/zorphy/api.txt" "$REPO_ROOT/zorphy/api.txt"
        run cp "$check_dir/zorphy_migrator/api.txt" "$REPO_ROOT/zorphy_migrator/api.txt"
        run cp "$check_dir/$CONSTRAINT_SNAPSHOT" "$REPO_ROOT/$CONSTRAINT_SNAPSHOT"
        rm -rf "$check_dir"
    fi

    # 6. Remove every UNTRACKED local override before staging — but KEEP the
    #    git-TRACKED ones (issue #330). `zorphy/example/pubspec_overrides.yaml`
    #    and `zorphy_annotation/pubspec_overrides.yaml` are committed (the
    #    example path-depends on zorphy_annotation, which is required to
    #    resolve); deleting them makes `dart pub get` for zorphy/zorphy/example
    #    fail with `zorphy from path is forbidden`, so the post-publish
    #    --enforce-lockfile step could not pass on the release tip. Only an
    #    override that is actually untracked/gitignored is removed.
    for pkg in zorphy zorphy_migrator zorphy/example; do
        local override="$pkg/pubspec_overrides.yaml"
        if [ -f "$override" ]; then
            if git -C "$REPO_ROOT" ls-files --error-unmatch "$override" >/dev/null 2>&1; then
                echo "  ⚠️ Keeping git-tracked $override (committed path override required to resolve)"
            else
                echo "🧹 Cleaning untracked $override..."
                run rm -f "$override"
            fi
        fi
    done

    # 7. Commit the verified locks + the bump together. Tolerate a no-op
    #    refresh (a re-run, or locks already current) so `set -e` cannot abort
    #    the release AFTER publishing but BEFORE the tag.
    echo "  == commit + push lock refresh + constraint bump"
    # Stage only the copied locks/constraints (never a blanket worktree add,
    # #1569); abort if the tree carries anything unexpected before committing.
    POST_PUBLISH_PATHS=(
        "zorphy_annotation/pubspec.lock"
        "zorphy/pubspec.lock"
        "zorphy_migrator/pubspec.lock"
        "zorphy/example/pubspec.lock"
        "zorphy_migrator/example/pubspec.lock"
        "zorphy/pubspec.yaml"
        "zorphy_migrator/pubspec.yaml"
        "zorphy_annotation/api.txt"
        "zorphy/api.txt"
        "zorphy_migrator/api.txt"
        "zorphy/test/release/dependency_constraints_unchanged_test.dart"
    )
    if $DRY_RUN; then
        echo "  [dry-run] would stage: ${POST_PUBLISH_PATHS[*]}"
        echo "  [dry-run] git commit -m \"chore: refresh lockfiles + internal constraints for v$VERSION\""
    else
        stage_release_paths "$REPO_ROOT" "${POST_PUBLISH_PATHS[@]}"
        run git -C "$REPO_ROOT" commit -m "chore: refresh lockfiles + internal constraints for v$VERSION" || echo "  ⚠️ No lock/constraint changes to commit"
    fi
    if $DRY_RUN; then
        echo "  [dry-run] git -C $REPO_ROOT push origin <current branch>"
    else
        git -C "$REPO_ROOT" push origin "$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD)"
    fi

    echo "✅ Post-publish verification passed — locks + constraints refreshed and pushed."
}

echo "🚀 Streamlining release for zorphy version $VERSION..."
echo "📍 Working directory: $REPO_ROOT"
if $DRY_RUN; then
    echo "dry run: nothing below is executed"
fi

# Helper for cross-platform sed
safe_sed() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        run sed -i '' "$1" "$2"
    else
        run sed -i "$1" "$2"
    fi
}

# Function to update package
update_package() {
    local pkg_dir="$1"
    local pkg_name="$2"

    echo "📝 Updating $pkg_name..."

    # Update pubspec version
    safe_sed "s/^version: .*/version: $VERSION/" "$pkg_dir/pubspec.yaml"

    # The package's own version constant. `test/version_test.dart` pins it to the
    # pubspec, and a release that bumps only the pubspec leaves the CLI banner
    # answering the previous version — which is how 3.3.8 shipped a constant that
    # read 3.3.6 and failed CI on master after the release.
    if [ -f "$pkg_dir/lib/src/version.dart" ]; then
        safe_sed "s/^const \(String \)\{0,1\}packageVersion = '[^']*';$/const String packageVersion = '$VERSION';/" \
            "$pkg_dir/lib/src/version.dart"
        if ! $DRY_RUN && ! grep -Fq "packageVersion = '$VERSION';" "$pkg_dir/lib/src/version.dart"; then
            echo "ERROR: failed to update $pkg_dir/lib/src/version.dart to '$VERSION'" >&2
            exit 1
        fi
    fi

    # Update CHANGELOG
    if [ -f "$pkg_dir/CHANGELOG.md" ]; then
        if grep -q "## \\[Unreleased\\]" "$pkg_dir/CHANGELOG.md"; then
            safe_sed "s/## \\[Unreleased\\]/## [$VERSION] - $DATE/" "$pkg_dir/CHANGELOG.md"
        elif ! grep -q "## \\[$VERSION\\]" "$pkg_dir/CHANGELOG.md"; then
            # If no Unreleased and no current version, insert at top (after potential title)
            if [[ "$OSTYPE" == "darwin"* ]]; then
                run sed -i '' "1i\\
## [$VERSION] - $DATE\\
\\
### Change\\
- $DESCRIPTION\\
" "$pkg_dir/CHANGELOG.md"
            else
                run sed -i "1i ## [$VERSION] - $DATE\\n\\n### Change\\n- $DESCRIPTION\\n" "$pkg_dir/CHANGELOG.md"
            fi
        fi
    fi
}

# 1. Update zorphy_annotation
update_package "zorphy_annotation" "zorphy_annotation"

# 2. Update zorphy
update_package "zorphy" "zorphy"

# 3. Update zorphy_migrator
update_package "zorphy_migrator" "zorphy_migrator"

# 3b. Root CHANGELOG. It is the monorepo release index and
# `zorphy/test/release/root_changelog_test.dart` gates it: a release that bumps
# the packages without adding its root line leaves the index lying about what
# shipped and turns master red until a human edits the file by hand (the drift
# #999 repaired for 3.3.4-3.3.9). Insert the new entry directly below the
# intro block, newest first, matching the hand-written entries' shape.
update_root_changelog() {
    local root_changelog="$REPO_ROOT/CHANGELOG.md"
    [ -f "$root_changelog" ] || return 0
    if grep -q "^## \\[$VERSION\\]" "$root_changelog"; then
        return 0
    fi
    # One trailing period is added by the entry template, so strip one from the
    # description first instead of printing "..".
    local description="${DESCRIPTION%.}"
    local tmp
    tmp="$(mktemp)"
    TMP_PATHS+=("$tmp")
    ROOT_VERSION="$VERSION" ROOT_DATE="$DATE" ROOT_DESCRIPTION="$description" \
        awk '
            !inserted && /^## \[/ {
                print "## [" ENVIRON["ROOT_VERSION"] "] - " ENVIRON["ROOT_DATE"]
                print ""
                print "- " ENVIRON["ROOT_DESCRIPTION"] ". Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md)."
                print ""
                inserted = 1
            }
            { print }
            END {
                if (!inserted) {
                    print ""
                    print "## [" ENVIRON["ROOT_VERSION"] "] - " ENVIRON["ROOT_DATE"]
                    print ""
                    print "- " ENVIRON["ROOT_DESCRIPTION"] ". Detail: [zorphy/CHANGELOG.md](zorphy/CHANGELOG.md)."
                }
            }
        ' "$root_changelog" > "$tmp"
    run mv "$tmp" "$root_changelog"
}

update_root_changelog

# 4. README (and docs-site) install snippets advertise the version being
#    released and move with this commit.
echo "📝 Updating README install snippets..."
sync_readme_versions "$REPO_ROOT"

# 4b. Internal `zorphy_annotation` constraints name the version being released
#     and move with this commit. The published artifact must never carry a
#     floor older than the annotation APIs its generated code uses (issue
#     #1226): the pin used to stay on the previously published line until
#     `post_publish_verify`, so zorphy 3.10.0 shipped `^3.9.6` while emitting
#     `ZorphyWireCodecTable`, which annotation 3.9.6 lacks. The per-release
#     snapshot advances with it, so the release tests see one consistent tree
#     in the pre-publish gate too; the post-publish bump below is a no-op.
echo "📝 Raising internal zorphy_annotation constraints to ^$VERSION..."
for p in zorphy zorphy_migrator; do
    safe_sed "s/zorphy_annotation: .*/zorphy_annotation: ^$VERSION/" "$p/pubspec.yaml"
done
safe_sed "s/'zorphy_annotation': '[^']*'/'zorphy_annotation': '^$VERSION'/" "$CONSTRAINT_SNAPSHOT"

# 5. Commit changes — stage only the explicit release-touched paths and abort
#    if anything else is dirty/untracked (never a blanket worktree add, #1569).
echo "🔨 Committing changes..."
RELEASE_PATHS=(
    "CHANGELOG.md"
    "README.md"
    "zorphy/README.md"
    "zorphy_annotation/README.md"
    "zorphy_migrator/README.md"
    "website/src/content/docs/guides/intro.md"
    "zorphy_annotation/pubspec.yaml"
    "zorphy_annotation/CHANGELOG.md"
    "zorphy_annotation/lib/src/version.dart"
    "zorphy/pubspec.yaml"
    "zorphy/lib/src/version.dart"
    "zorphy/CHANGELOG.md"
    "zorphy_migrator/pubspec.yaml"
    "zorphy_migrator/lib/src/version.dart"
    "zorphy_migrator/CHANGELOG.md"
    "zorphy/test/release/dependency_constraints_unchanged_test.dart"
)
if $DRY_RUN; then
    echo "  [dry-run] would stage: ${RELEASE_PATHS[*]}"
    echo "  [dry-run] git commit -m \"chore: release v$VERSION\""
else
    stage_release_paths "$REPO_ROOT" "${RELEASE_PATHS[@]}"
    run git commit -m "chore: release v$VERSION" || echo "  ⚠️ No changes to commit"
fi

# 5b. Pre-publish gate — abort BEFORE any push or publish unless the release
# commit's constraints are satisfiable against published versions (issue #325).
pre_publish_gate

# 6. Create PR — only from a release BRANCH. From the base branch `gh pr
#    create` has no head to compare and prompts interactively ("Where should we
#    push the 'master' branch?"), which blocks the release until somebody
#    answers. A direct-to-master release takes the tag path instead.
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo '')"
if $DRY_RUN; then
    echo "🔄 Would create a pull request: chore: release v$VERSION"
elif [ -z "$CURRENT_BRANCH" ]; then
    echo "  ℹ️ Not a git checkout — no release PR to open"
elif [ "$CURRENT_BRANCH" = "master" ]; then
    echo "  ℹ️ Releasing from master — no release PR to open"
elif command -v gh &> /dev/null; then
    echo "🔄 Creating/Updating pull request..."
    PR_TITLE="chore: release v$VERSION"
    PR_BODY="Release version v$VERSION\\n\\n$DESCRIPTION"

    if gh pr list --head "$CURRENT_BRANCH" --json number | grep -q "\"number\""; then
        echo "  ✓ PR already exists for branch $CURRENT_BRANCH"
    else
        gh pr create --title "$PR_TITLE" --body "$PR_BODY" --base master || echo "  ⚠️ Could not create PR automatically"
    fi
fi

# Retry knobs for publish_after_indexing (the defaults preserve the historical
# 10x15s backoff; the env overrides exist so the release logic is testable and
# re-runnable faster without editing the script).
PUBLISH_MAX_ATTEMPTS="${ZORPHY_PUBLISH_MAX_ATTEMPTS:-10}"
PUBLISH_RETRY_DELAY="${ZORPHY_PUBLISH_RETRY_DELAY:-15}"

# Publishes one package, retrying until pub.dev has indexed the packages before it.
# A non-duplicate failure is fatal only when $3 is true (zorphy_annotation, the
# kernel package — issue #1559): a release that never published its annotation
# must not continue to zorphy/zorphy_migrator. The duplicate match is the exact
# pub.dev phrase, not a loose "already" substring, so unrelated warnings are
# not mistaken for an idempotent re-run.
publish_after_indexing() {
    local pkg_dir="$1"
    local pkg_name="$2"
    local hard_fail="${3:-false}"

    echo "📦 Publishing $pkg_name v$VERSION..."
    cd "$REPO_ROOT/$pkg_dir"
    if $DRY_RUN; then
        run dart pub publish --force
        return
    fi
    local attempt output
    for attempt in $(seq 1 "$PUBLISH_MAX_ATTEMPTS"); do
        if dart pub get > /dev/null 2>&1; then
            if output="$(dart pub publish --force 2>&1)"; then
                printf '%s\n' "$output" | tail -3
                return
            fi
            # Re-running a release that already reached pub.dev: the exact
            # duplicate-version phrase means success — not something to retry
            # for minutes, and not an unrelated warning.
            if printf '%s\n' "$output" | grep -qiE 'already exists|already been published'; then
                echo "  ✓ $pkg_name v$VERSION is already published"
                return
            fi
            printf '%s\n' "$output" | tail -5
        fi
        if [ "$attempt" -lt "$PUBLISH_MAX_ATTEMPTS" ]; then
            echo "  ⏳ Waiting for pub.dev indexing (attempt $attempt/$PUBLISH_MAX_ATTEMPTS)..."
            sleep "$PUBLISH_RETRY_DELAY"
        fi
    done
    if [ "$hard_fail" = "true" ]; then
        echo "❌ $pkg_name v$VERSION publish failed after $PUBLISH_MAX_ATTEMPTS attempts" >&2
        exit 1
    fi
    echo "  ⚠️ $pkg_name publish failed after $PUBLISH_MAX_ATTEMPTS attempts"
}

# 7. Publish to pub.dev directly (Topological order: zorphy_annotation -> zorphy -> zorphy_migrator)
# zorphy_annotation is the kernel package: a non-duplicate publish failure
# aborts the release here instead of shipping zorphy/zorphy_migrator against a
# missing annotation (issue #1559).
publish_after_indexing "zorphy_annotation" "zorphy_annotation" true
publish_after_indexing "zorphy" "zorphy" false
publish_after_indexing "zorphy_migrator" "zorphy_migrator" false

# 7b. Post-publish verification (issue #325) — now that all 3 packages are
# published, regenerate + enforce the locks in a fresh clone, run the release
# guard tests, and push the lock refresh as the release's final base-green
# commit. This is the CI-equivalent lockfile gate the pre-publish phase cannot
# run, and it must land BEFORE the tag is created.
post_publish_verify

echo "🏷️ Creating and pushing git tags..."
cd "$REPO_ROOT"
run git tag -a "annotation-v$VERSION" -m "Release zorphy_annotation $VERSION" || echo "  ⚠️ Tag annotation-v$VERSION already exists"
run git tag -a "$RELEASE_TAG" -m "Release zorphy $VERSION" || echo "  ⚠️ Tag $RELEASE_TAG already exists"
run git tag -a "migrator-v$VERSION" -m "Release zorphy_migrator $VERSION" || echo "  ⚠️ Tag migrator-v$VERSION already exists"

echo "📤 Pushing changes and tags to origin..."
if $DRY_RUN; then
    echo "  [dry-run] git push origin <current branch>"
    echo "  [dry-run] git push origin --tags"
else
    git push origin "$(git rev-parse --abbrev-ref HEAD)"
    git push origin --tags || true
fi

# 8. GitHub release. Every version release publishes one automatically, with
#    the changelog section for the version as its body. The tag must already be
#    on the remote, which the push above guarantees.
create_github_release

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
if $DRY_RUN; then
    echo "dry run complete: v$VERSION was NOT modified, committed, tagged, pushed or published."
else
    echo "✅ Release v$VERSION published, tags pushed and GitHub release created!"
fi
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
