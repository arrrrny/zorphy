#!/usr/bin/env bash
# check_lockstep_consumer.sh — a FRESH consumer must resolve and compile
# against this checkout's zorphy_annotation (issue #955).
#
# 3.3.3 shipped a source-breaking change to `ZorphyEntityDescriptor<T>` in a
# PATCH release: the scalar accessors moved onto `ZorphySingleKeyDescriptor<T>`.
# The package's own suites stayed green because every internal call site moved
# with the change; the first thing to notice was a published consumer that a
# fresh `pub get` resolved onto the new annotation. This gate is that consumer,
# reduced to its smallest shape: a throwaway package that depends on the
# workspace package by path, whose `main()` types the descriptor surface
# generically. A member that leaves the base interface is a compile error HERE,
# before the release, not a broken kernel after it.
#
# Usage: bash scripts/check_lockstep_consumer.sh
# Exit 0 = the fresh consumer resolved and compiled; 1 = it did not.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DART="${DART:-dart}"

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/zorphy-lockstep-consumer.XXXXXX")"
trap 'rm -rf "$WORK_DIR"' EXIT

# The SDK floor is the annotation's own constraint, read from its pubspec:
# a hardcoded copy silently tests the wrong SDK when the package moves.
SDK_CONSTRAINT="$(
  sed -n 's/^[[:space:]]*sdk:[[:space:]]*//p' "$ROOT_DIR/zorphy_annotation/pubspec.yaml" \
    | head -n 1 | tr -d '"'
)"
if [ -z "$SDK_CONSTRAINT" ]; then
  echo "check_lockstep_consumer: could not read the SDK constraint from zorphy_annotation/pubspec.yaml" >&2
  exit 1
fi

mkdir -p "$WORK_DIR/bin"
cat > "$WORK_DIR/pubspec.yaml" <<EOF
name: zorphy_lockstep_consumer
publish_to: none

environment:
  sdk: "$SDK_CONSTRAINT"

dependencies:
  zorphy_annotation:
    path: $ROOT_DIR/zorphy_annotation
EOF

cat > "$WORK_DIR/bin/main.dart" <<'EOF'
// A consumer's legacy call sites, typed on the BASE descriptor: the shape
// that stopped compiling when the scalar accessors moved to
// ZorphySingleKeyDescriptor in 3.3.3 (issue #955).
import 'package:zorphy_annotation/zorphy_annotation.dart';

Object keyOf<T extends ZorphyEntityBase>(
  ZorphyEntityDescriptor<T> descriptor,
  T entity,
) => descriptor.principalKeyOf(entity);

Field<T, Object?> keyFieldOf<T extends ZorphyEntityBase>(
  ZorphyEntityDescriptor<T> descriptor,
) => descriptor.principalKeyField;

void main() {}
EOF

echo "== resolving the fresh consumer (SDK $SDK_CONSTRAINT)"
(cd "$WORK_DIR" && "$DART" pub get)

echo "== compiling the fresh consumer"
(cd "$WORK_DIR" && "$DART" run bin/main.dart)

echo "OK: a fresh consumer resolves and compiles against zorphy_annotation"
