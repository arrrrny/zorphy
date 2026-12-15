#!/bin/bash
# run_analyze.sh — analyze every package through the monorepo scripts.yaml.
#
# The report this script used to write by hand (per-file ERROR counts from a
# hardcoded sandbox path) is now `sip run analyze`: it runs `dart analyze` in
# zorphy_annotation, zorphy, zorphy_migrator and zorphy/example from the
# monorepo root. Extra arguments are forwarded to sip, e.g.
#   ./scripts/run_analyze.sh --loud
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$(dirname "$SCRIPT_DIR")"

exec sip run analyze --bail "$@"
