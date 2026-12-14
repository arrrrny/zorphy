#!/usr/bin/env bash
# check_version_sync.sh — Fails if zorphy, zorphy_annotation, and zorphy_migrator versions diverge,
# or if zorphy / zorphy_migrator depend on zorphy_annotation through anything other than a local path
# or an admissible pin.
# Usage: ./scripts/check_version_sync.sh
# Exit code: 0 = in sync, 1 = diverged.
#
# Two pins are admissible, because a release has two legitimate shapes and this
# script has to be runnable in both (issue #1104 shipped with them contradicting
# each other):
#
#   * `^<current version>` — the POST-publish shape publish.sh writes once the
#     new versions are on pub.dev;
#   * `^<previously published version>` — the PRE-publish shape a release commit
#     carries, because the version it names is not on the registry yet. The
#     `^<version>` bump cannot land in the same commit as the version bump: the
#     pristine clone the pre-publish gate resolves has no such version to
#     resolve against.
#
# `check_internal_constraints.sh` holds the other half of the same invariant (a
# pin must ADMIT the previously published release and stay on its base line), so
# between them exactly the two shapes above are legal and a pin two releases
# stale is still rejected. The previously published version is read from the
# `annotation-v*` tags, the same source that script uses, so the two cannot
# disagree about what "previously published" means.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(dirname "$SCRIPT_DIR")"

ZORPHY_VER="$(grep '^version:' "$ROOT_DIR/zorphy/pubspec.yaml" | head -1 | awk '{print $2}')"
ZA_VER="$(grep '^version:' "$ROOT_DIR/zorphy_annotation/pubspec.yaml" | head -1 | awk '{print $2}')"
ZM_VER="$(grep '^version:' "$ROOT_DIR/zorphy_migrator/pubspec.yaml" | head -1 | awk '{print $2}')"

if [ "$ZORPHY_VER" != "$ZA_VER" ] || [ "$ZORPHY_VER" != "$ZM_VER" ]; then
  echo "ERROR: version mismatch — zorphy=$ZORPHY_VER, zorphy_annotation=$ZA_VER, zorphy_migrator=$ZM_VER"
  exit 1
fi

# The last published annotation release, from the tags in this checkout. With no
# tags (a shallow or tarball checkout) only the post-publish shape is admissible
# and the message says so rather than silently widening the check.
PREVIOUS="$(git -C "$ROOT_DIR" tag --list 'annotation-v*' --sort=-v:refname 2>/dev/null \
  | head -n 1 | sed 's/^annotation-v//' || true)"

admissible() {
  local constraint="$1"
  [ "$constraint" = "path" ] && return 0
  [ "$constraint" = "^$ZORPHY_VER" ] && return 0
  if [ -n "$PREVIOUS" ] && [ "$PREVIOUS" != "$ZORPHY_VER" ] && [ "$constraint" = "^$PREVIOUS" ]; then
    return 0
  fi
  return 1
}

for pkg in zorphy zorphy_migrator; do
  PUBSPEC="$ROOT_DIR/$pkg/pubspec.yaml"
  CONSTRAINT="$(awk '
    /^  zorphy_annotation:[ \t]*[^ \t]/ { print $2; exit }
    /^  zorphy_annotation:[ \t]*$/ { in_dep = 1; next }
    in_dep && /^    path:/ { print "path"; exit }
    in_dep && /^  [^ ]/ { exit }
  ' "$PUBSPEC")"
  if ! admissible "$CONSTRAINT"; then
    if [ -z "$PREVIOUS" ] || [ "$PREVIOUS" = "$ZORPHY_VER" ]; then
      echo "ERROR: $pkg/pubspec.yaml must depend on zorphy_annotation: ^$ZORPHY_VER (found: ${CONSTRAINT:-none})"
    else
      echo "ERROR: $pkg/pubspec.yaml must depend on zorphy_annotation: ^$ZORPHY_VER or ^$PREVIOUS, the last published release (found: ${CONSTRAINT:-none})"
    fi
    exit 1
  fi
done

echo "OK: all 3 packages at version $ZORPHY_VER, with matching zorphy_annotation dependency constraints"
