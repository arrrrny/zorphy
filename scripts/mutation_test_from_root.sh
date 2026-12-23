#!/usr/bin/env bash
# mutation_test_from_root.sh -- run the zorphy-pinned zuraffa_mutation_test
# from a checkout root, not from the package directory.
#
# The shared mutation gate re-spells a cross-package manifest from the
# repository root (zuraffa_mutation_gate#78): an emitted shard config names
# `zorphy/lib/...` / `zorphy_annotation/lib/...` entries (never `..`) and each
# command carries its own `working-directory="zorphy"`. `zuraffa_mutation_test`
# resolves every <file> entry against ITS working directory, so a sweep of an
# emitted config must start at that root -- while the executable itself is a
# dev dependency of the `zorphy` package. This resolves the executable through
# that package's config and runs it from the requested root.
#
# Usage:
#   scripts/mutation_test_from_root.sh [--root <checkout>] [mutation_test args...]
#
# --root names the checkout whose `zorphy/.dart_tool/package_config.json` is
# used and where the sweep runs (default: this repository's root). It exists
# for the kill-set base slice, which sweeps a detached worktree while writing
# its report into this checkout.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ "${1:-}" = "--root" ]; then
    [ $# -ge 2 ] || { echo "mutation_test_from_root: --root needs a directory" >&2; exit 2; }
    ROOT="$(cd "$2" && pwd)"
    shift 2
fi
CONFIG="$ROOT/zorphy/.dart_tool/package_config.json"
if [ ! -f "$CONFIG" ]; then
    echo "mutation_test_from_root: $CONFIG is missing; run 'dart pub get' in $ROOT/zorphy" >&2
    exit 2
fi
ENTRY="$(python3 - "$CONFIG" <<'PY'
import json, os, sys, urllib.parse

config = os.path.abspath(sys.argv[1])
with open(config) as handle:
    packages = json.load(handle)['packages']
for package in packages:
    if package['name'] != 'zuraffa_mutation_test':
        continue
    root = urllib.parse.unquote(urllib.parse.urlparse(package['rootUri']).path)
    if not os.path.isabs(root):
        root = os.path.normpath(os.path.join(os.path.dirname(config), root))
    print(os.path.join(root, 'bin', 'zuraffa_mutation_test.dart'))
    break
PY
)"
if [ -z "$ENTRY" ] || [ ! -f "$ENTRY" ]; then
    echo "mutation_test_from_root: zuraffa_mutation_test is not resolved by $CONFIG" >&2
    exit 2
fi
cd "$ROOT"
# The package config is zorphy's: the executable and every import it loads
# resolve from the same lockfile the gate that emitted the config used.
exec dart --packages="$CONFIG" run "$ENTRY" "$@"
