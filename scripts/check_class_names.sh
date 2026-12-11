#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
cd "$ROOT"

# Enumerate every tracked Dart file across the WHOLE monorepo, not only the
# lib/bin/test/benchmark subdirectories of each package: a future `Impl` class
# or file under tool/, .gym/ or any other root must be caught too (the issue
# asks for a monorepo-wide ban). Generated outputs (*.zorphy.dart, *.g.dart)
# are excluded.
#
# Two passes, and NEITHER spawns a process per file: the file list is collected
# once (`git ls-files`), the FILE_NAME check is a few hundred bash built-ins,
# and the CLASS_NAME scan is ONE `awk` over every collected file. The earlier
# shape forked an `awk` per file (~430 on this tree, ~10 s of pure fork cost),
# which under the merge gate's parallel `dart test` run pushed this script past
# the 30 s test timeout and failed a test that had nothing to complain about —
# a timing failure, not a naming one (Hard Rule 4: deterministic assertions).
scanned=0
violations=0
files=()
while IFS= read -r -d '' file; do
  case "$file" in
    *.zorphy.dart|*.g.dart) continue ;;
  esac
  [ -f "$file" ] || continue
  scanned=$((scanned + 1))
  files+=("$file")

  # Basenames only: parent paths such as simple_class are not file names.
  # The FILE_NAME ban targets the `impl` letters ending a naming segment
  # (immediately followed by a non-lowercase char or end of the basename), so a
  # name that merely CONTAINS the letters inside a longer lowercase word
  # (simple.dart, implementation.dart) is NOT rejected, while
  # cost_guards_impl.dart / COST_IMPL.dart are.
  basename="${file##*/}"
  if [[ "$basename" =~ [Ii][Mm][Pp][Ll]([^a-z]|$) ]]; then
    printf 'FILE_NAME %s\n' "$file"
    violations=1
  fi
done < <(git ls-files -z --cached --others --exclude-standard -- '*.dart')

if [ "$scanned" -eq 0 ]; then
  echo "No tracked Dart files found under $ROOT" >&2
  exit 2
fi

# Any type identifier (class/enum/mixin/extension) whose name carries an
# `Impl` naming segment is banned, with the SAME token rule as the FILE_NAME
# check (case-insensitive `impl` letters, segment ends at a non-lowercase
# boundary) so neither rejects a legitimate name such as `Simple`.
#
# The awk pass blanks out comments (// line, /* block, nested) and string
# literals (single/double, and triple-quoted forms) BEFORE matching, so a
# declaration mentioned only in a comment or string is not flagged, and it
# matches a declaration keyword and its name across arbitrary whitespace
# (including a newline between `class` and `BadImpl`). It prints the 1-based
# line of each offending declaration's keyword, prefixed with the file it came
# from.
#
# Every per-file piece of state (the cleaned buffer and the comment/string
# state machine) resets at `FNR == 1`, and `flush()` runs at each file boundary
# and once more at END, so one invocation scans the whole list with exactly the
# per-file results the per-file invocations produced.
while IFS= read -r line; do
  [ -n "$line" ] || continue
  printf 'CLASS_NAME %s\n' "$line"
  violations=1
done < <(awk '
  # Blank comments and string-literal contents, preserving length and
  # newlines so reported line numbers stay correct. State carried across
  # lines: "block" (block-comment depth in `depth`), "str" (delimiter in
  # `q`), "triple" (delimiter in `q3`). `//` comments end at the newline.
  function blank(buf,   out, n, i, c, two, three) {
    out = ""; n = length(buf); i = 1
    while (i <= n) {
      c = substr(buf, i, 1); two = substr(buf, i, 2); three = substr(buf, i, 3)
      if (state == "block") {
        if (two == "/*") { depth++; out = out "  "; i += 2; continue }
        if (two == "*/") { depth--; out = out "  "; i += 2; if (depth <= 0) state = "normal"; continue }
        out = out " "; i++; continue
      }
      if (state == "triple") {
        if (three == q3) { state = "normal"; out = out "   "; i += 3; continue }
        if (c == "\\") { out = out "  "; i += 2; continue }
        out = out " "; i++; continue
      }
      if (state == "str") {
        if (c == "\\") { out = out "  "; i += 2; continue }
        if (c == q) { state = "normal"; out = out " "; i++; continue }
        out = out " "; i++; continue
      }
      # normal state
      if (two == "//") { out = out sprintf("%*s", n - i + 1, ""); break }
      if (two == "/*") { state = "block"; depth = 1; out = out "  "; i += 2; continue }
      if (c == "\047" || c == "\042") {
        q = c
        if (three == c c c) { state = "triple"; q3 = c c c; out = out "   "; i += 3; continue }
        state = "str"; out = out " "; i++; continue
      }
      out = out c; i++
    }
    return out
  }
  # Report every offending declaration in the buffer accumulated for ONE file.
  function flush(   re, rest, start, len, prefix, line) {
    if (cleaned == "") return
    # (^|non-identifier) keyword, whitespace (incl. newlines), name prefix,
    # the `impl` segment, ending at a non-lowercase boundary.
    re = "(^|[^[:alnum:]_$])(class|enum|mixin|extension)[^[:alnum:]_$]+[A-Za-z0-9_$]*[Ii][Mm][Pp][Ll]([^a-z]|$)"
    rest = cleaned
    while (match(rest, re)) {
      start = RSTART; len = RLENGTH
      prefix = substr(rest, 1, start - 1)
      line = 1 + gsub(/\n/, "\n", prefix)
      printf "%s:%d\n", current, line
      rest = substr(rest, start + len - 1)
    }
    cleaned = ""
  }
  FNR == 1 {
    flush()
    current = FILENAME
    state = "normal"; depth = 0; q = ""; q3 = ""; cleaned = ""
  }
  { cleaned = cleaned blank($0) "\n" }
  END { flush() }
' "${files[@]}")

if [ "$violations" -ne 0 ]; then
  echo "Impl class/file naming policy violated." >&2
  exit 1
fi

echo "Class and file naming gate passed."
