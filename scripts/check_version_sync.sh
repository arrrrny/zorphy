#!/usr/bin/env bash
# check_version_sync.sh — Fails if zorphy, zorphy_annotation, and zorphy_migrator versions diverge,
# or if zorphy / zorphy_migrator depend on zorphy_annotation through anything other than a local path
# or an admissible pin.
# Usage: ./scripts/check_version_sync.sh
# Exit code: 0 = in sync, 1 = diverged.
#
# The strict invariant is enforced by `check_internal_constraints.sh` (issue
# #1226): each internal `zorphy_annotation` constraint must NAME the release
# being cut — its base matches the version and its floor EQUALS the release
# version (`^<version>`), because zorphy's generator emits code referencing
# annotation APIs from the same synchronized release. The older rule (merely
# ADMITTING the previously published release) is superseded: it let a stale
# floor ship. This script complements it — it checks the three packages are
# version-locked and that each `zorphy_annotation` dependency is a local path or
# an admissible pin (a caret on the current or the previously published
# version, or `path`) that the pre-publish pristine clone can resolve. The
# previously published version is read from the `annotation-v*` tags, the same
# source `check_internal_constraints.sh` uses.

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

# Verify every package's lib/src/version.dart constant matches pubspec.yaml.
for pkg in zorphy_annotation zorphy zorphy_migrator; do
  VER_FILE="$ROOT_DIR/$pkg/lib/src/version.dart"
  [ -f "$VER_FILE" ] || continue
  CONST_VER="$(sed -nE "s/^const (String )?packageVersion = '([^']*)';$/\2/p" "$VER_FILE" | head -n 1)"
  if [ "$CONST_VER" != "$ZORPHY_VER" ]; then
    echo "ERROR: $pkg/lib/src/version.dart packageVersion='${CONST_VER:-missing}' does not match pubspec version '$ZORPHY_VER'"
    exit 1
  fi
done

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
