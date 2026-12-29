#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# test-kind: behavioural
# A utility that picks its colours by itself shows them at a terminal, and
# prints plain text into a pipe, on a dumb terminal and with NO_COLOR.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
export REPO_ROOT
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/colours.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT

# coloured TEXT: yes when an escape sequence for a colour is in it.
coloured() { [[ "$1" == *$'\033['*m* ]] && echo yes || echo no; }

# at TERM NO_COLOR SCRIPT WORD...: whether SCRIPT is in colour at a terminal.
at() {
  local term="$1" plain="$2" script="$3"
  coloured "$(HOME="$WORK" TERM="$term" NO_COLOR="$plain" at_terminal "" "$BASH" "$REPO_ROOT/$script" "${@:4}" 2>&1)"
}

while read -r script line; do
  read -ra words <<<"$line"
  test_start "$(basename "$script")_in_colour_only_where_it_can"
  assert_equals "yes" "$(at xterm "" "$script" "${words[@]}")" "at a terminal"
  assert_equals "no" "$(at dumb "" "$script" "${words[@]}")" "not at a dumb one"
  assert_equals "no" "$(at xterm 1 "$script" "${words[@]}")" "nor with NO_COLOR"
  assert_equals "no" "$(coloured "$(HOME="$WORK" TERM=xterm NO_COLOR="" "$BASH" "$REPO_ROOT/$script" "${words[@]}" 2>&1 </dev/null)")" "nor in a pipe"
done <<'EOF'
defaults/dot_local/bin/executable_b64 --help
defaults/dot_local/bin/executable_epoch --help
defaults/dot_local/bin/executable_git-ai-commit --bogus
defaults/dot_local/bin/executable_git-ai-diff --bogus
defaults/dot_local/bin/executable_hashsum --all text
EOF

print_summary
