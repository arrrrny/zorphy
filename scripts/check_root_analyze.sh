#!/usr/bin/env bash
# check_root_analyze.sh — the root package's bare `dart analyze` must be clean.
#
# The root package (zorphy_monorepo) is dev-tooling-only (scripts/, no lib/).
# scripts/emitter_smoke/ is build-context-only: its probes import
# package:zuraffa_core / package:build / package:zorphy/builder.dart and
# generated *.zorphy.dart parts that exist only after a build_runner run in a
# generated package (the emitter-smoke phase / downstream-compat guard copy them
# into one). A bare root `dart analyze` must not carry those build-context
# diagnostics. See issue #1742 and scripts/README.md.
set -euo pipefail
cd "$(dirname "$0")/.."

# Bootstrap the nested packages so the root analyze resolves them — this matches
# a bootstrapped dev workspace and the issue's reproduction (91 issues, all in
# scripts/emitter_smoke, on a populated workspace).
for d in . zorphy zorphy_annotation zorphy_migrator \
         zorphy/example zorphy_annotation/example zorphy_migrator/example; do
  ( cd "$d" && dart pub get >/dev/null )
done

set +e
out="$(dart analyze 2>&1)"
rc=$?
set -e

issues="$(printf '%s\n' "$out" | grep -cE '^[[:space:]]*(error|warning|info) - ' || true)"
if [ "$rc" -ne 0 ] || [ "$issues" -ne 0 ]; then
  echo "FAIL: root 'dart analyze' reports ${issues} issue(s) (exit ${rc}):" >&2
  printf '%s\n' "$out" | grep -E '^[[:space:]]*(error|warning|info) - ' | head -50 >&2
  exit 1
fi
echo "OK: root 'dart analyze' is clean"
