#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# A table fits the terminal it is drawn on: the widest column gives way and
# its long cells end in "…". A file, a pipe and a screen reader get it whole.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
# shellcheck source=../../framework/assertions.sh
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK:?}"' EXIT
export LC_ALL=C.UTF-8 NO_COLOR=1 DOTFILES_NO_TUI=1
unset DOTFILES_ACCESSIBILITY

LONG="/a/path/that/goes/on/$(printf 'and-on/%.0s' 1 2 3 4 5 6 7 8 9 10)end"
cat >"${WORK:?}/table.sh" <<EOF
source "$REPO_ROOT/lib/dot/ui.sh"
ui_table_begin "Tool" "Version" "Source" "Requested"
ui_table_add "node" "24.14.0" "$LONG" "latest"
ui_table_add "go" "1.27.1" "~/x" ""
ui_table_end
EOF

# on_terminal COLS: the table as drawn on a terminal COLS wide.
on_terminal() {
  python3 "$REPO_ROOT/tests/framework/pty_run.py" --timeout 20 --cols "$1" -- \
    "${BASH:-bash}" "$WORK/table.sh" | tr -d '\r'
}
widest() { awk '{ if (length($0) > n) n = length($0) } END { print n + 0 }'; }

for cols in 60 80 100; do
  test_start "table_fits_${cols}_columns"
  out="$(on_terminal "$cols")"
  assert_true "(( $(widest <<<"$out") <= $cols ))" "no line is wider than the terminal"
  assert_contains "…" "$out" "the long cell says that it goes on"
  assert_contains "latest" "$out" "the column after it is there"
  assert_contains "~/x" "$out" "a short cell is whole"
done

test_start "table_that_fits_is_whole"
out="$(on_terminal 200)"
assert_contains "$LONG" "$out" "nothing is cut on a wide terminal"

test_start "table_is_whole_where_nothing_wraps"
assert_contains "$LONG" "$("${BASH:-bash}" "$WORK/table.sh")" "in a pipe"
assert_contains "$LONG" "$(DOTFILES_ACCESSIBILITY=1 on_terminal 60)" "for a screen reader"

print_summary
