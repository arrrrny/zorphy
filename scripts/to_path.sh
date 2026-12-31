#!/bin/bash

# Development setup script for zorphy - updates pubspec references to use local paths
# Usage: ./scripts/to_path.sh
#
# This script switches package dependencies to use local path references for development.

set -e

# Get script directory and navigate to monorepo root
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$SCRIPT_DIR")"
cd "$REPO_ROOT"

echo "🔧 Switching to path references for development..."
echo "📍 Working directory: $REPO_ROOT"
echo ""

# Point zorphy_annotation at the local checkout from zorphy/pubspec_overrides.yaml,
# leaving the published constraint in zorphy/pubspec.yaml alone — the override is
# what redirects resolution. Existing overrides (an analyzer pin, for the CI
# compat matrix) are preserved, and an existing file is never overwritten.
echo "📝 Updating zorphy/pubspec_overrides.yaml..."
OVERRIDES_FILE="zorphy/pubspec_overrides.yaml"
ANNOTATION_KEY="zorphy_annotation"
ANNOTATION_PATH="../zorphy_annotation"

# Restores the traps that were active before write_annotation_override changed
# them. Each argument is `trap -p` output (`trap -- '<action>' <SIGNALS>`) or
# empty when no trap was installed for that signal (the three are EXIT, INT,
# TERM in order). Re-installs each spec directly — splitting off the action and
# the signal list and unescaping bash's '\''. embedded-quote form, without
# re-parsing the spec as code. An empty spec restores that signal to its
# default (cleared), matching the previous behaviour.
restore_traps() {
  local q bs pat rep spec rest tail action_quoted action signals index
  q=$(printf "\047")
  bs=$(printf "\134")
  pat="${q}${bs}${bs}${q}${q}"
  rep="${q}"
  index=0
  for spec in "${1:-}" "${2:-}" "${3:-}"; do
    index=$((index + 1))
    if [ -z "$spec" ]; then
      case "$index" in
        1) trap - EXIT ;;
        2) trap - INT ;;
        3) trap - TERM ;;
      esac
      continue
    fi
    rest="${spec#trap -- }"
    tail="${rest##*\'}"
    signals="${tail# }"
    action_quoted="${rest:0:${#rest}-${#tail}}"
    action="${action_quoted:1:${#action_quoted}-2}"
    action="${action//$pat/$rep}"
    trap "$action" $signals
  done
}

# Writes a `dependency_overrides:` block carrying the local path entry, merging
# into whatever the file already pins:
#   - an existing entry is replaced whether it is a scalar
#     (`zorphy_annotation: ^2.4.3`) or a mapping;
#   - the entry lands INSIDE the block, before the next top-level key
#     (`resolution: workspace`, say), so the file stays valid YAML;
#   - every other line is preserved — no heredoc overwrite of a file that
#     already exists.
write_annotation_override() {
  local file="$1"
  local tmp
  if [ ! -s "$file" ]; then
    mkdir -p "$(dirname "$file")"
    printf 'dependency_overrides:\n  %s:\n    path: %s\n' \
      "$ANNOTATION_KEY" "$ANNOTATION_PATH" > "$file"
    return
  fi
  tmp="$(mktemp "${TMPDIR:-/tmp}/to_path.XXXXXX")" || return 1
  # The temp file is removed on every exit path, including a failed awk under
  # `set -e` (issue #1111). The path travels through a global and the trap body
  # is single-quoted: interpolating it into the body would execute the rest of
  # a TMPDIR containing a quote, and a local is out of scope by the time an EXIT
  # trap runs. The previous traps are restored afterwards, never cleared, so a
  # caller's traps survive. INT/TERM exit so the EXIT trap still fires.
  TO_PATH_TMP="$tmp"
  local prev_exit prev_int prev_term
  prev_exit="$(trap -p EXIT)"
  prev_int="$(trap -p INT)"
  prev_term="$(trap -p TERM)"
  trap 'rm -f -- "$TO_PATH_TMP"' EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  awk -v key="$ANNOTATION_KEY" -v path="$ANNOTATION_PATH" '
    function indent_of(s) {
      match(s, /^ */)
      return RLENGTH
    }
    function emit_range(a, b, i) {
      for (i = a; i <= b; i++) print buf[i]
    }
    { buf[NR] = $0 }
    END {
      n = NR
      header = 0
      for (i = 1; i <= n; i++) {
        if (buf[i] ~ /^dependency_overrides:[[:space:]]*$/) {
          header = i
          break
        }
      }
      if (header == 0) {
        print "dependency_overrides:"
        print "  " key ":"
        print "    path: " path
        emit_range(1, n)
        exit
      }
      # The block ends at the next top-level key, so the entry is inserted
      # before it instead of being appended after it.
      block_end = n + 1
      for (i = header + 1; i <= n; i++) {
        if (buf[i] ~ /^[^[:space:]]/) {
          block_end = i
          break
        }
      }
      entry = 0
      for (i = header + 1; i < block_end; i++) {
        trimmed = buf[i]
        sub(/^[[:space:]]+/, "", trimmed)
        if (index(trimmed, key ":") == 1) {
          entry = i
          break
        }
      }
      skip_until = 0
      if (entry > 0) {
        entry_indent = indent_of(buf[entry])
        skip_until = entry
        for (i = entry + 1; i < block_end; i++) {
          if (buf[i] ~ /^[[:space:]]*$/) continue
          if (indent_of(buf[i]) > entry_indent) {
            skip_until = i
            continue
          }
          break
        }
      }
      emit_range(1, header)
      if (entry > 0) emit_range(header + 1, entry - 1)
      else emit_range(header + 1, block_end - 1)
      print "  " key ":"
      print "    path: " path
      if (entry > 0) emit_range(skip_until + 1, block_end - 1)
      emit_range(block_end, n)
    }
  ' "$file" > "$tmp" \
    || { rm -f -- "$tmp"; restore_traps "$prev_exit" "$prev_int" "$prev_term"; return 1; }
  mv "$tmp" "$file"
  restore_traps "$prev_exit" "$prev_int" "$prev_term"
}

write_annotation_override "$OVERRIDES_FILE"

echo "  ✓ Updated zorphy_annotation to use local path in pubspec_overrides.yaml"
echo ""
cd "$REPO_ROOT"

echo "✅ Successfully updated to path references for development!"
echo ""
echo "📦 Active Dependencies:"
echo "   • zorphy → zorphy_annotation: ../zorphy_annotation (via pubspec_overrides.yaml)"
echo ""
echo "✨ All packages now use local path references!"