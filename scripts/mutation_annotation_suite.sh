#!/usr/bin/env bash
# The `zorphy_annotation` suite, as one mutation-gate ladder step.
#
# The `zorphy` manifest grades the annotation tree through `../zorphy_annotation/`
# entries, but the ladder's first two commands run `dart test` in the `zorphy`
# package — they reach those files only through zorphy's own runtime tests, and a
# descriptor extension whose behaviour is asserted by the ANNOTATION package's
# tests is then graded by tests that never call it. Two mutants of
# `lib/src/zorphy_entity_descriptor.dart` survived the whole runtime suite for
# exactly that reason.
#
# This is the last rung, not a replacement: `mutation_test` stops at the first
# command whose result is not `undetected`, so the cheap runtime pass kills most
# mutants and only its survivors pay for this one.
set -uo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../zorphy_annotation" || exit 2

# `-j 2`, like every other rung: the gate runs several mutants at once, and a
# default-concurrency suite multiplies that instead of using it.
exec dart test -j 2
