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
ui_table_add "a-longer-name" "2026.12.21" "~/x" "2026.12.21"
ui_table_end
EOF

# on_terminal COLS: the table as drawn on a terminal COLS wide.
on_terminal() {
  python3 "$REPO_ROOT/tests/framework/pty_run.py" --timeout 20 --cols "$1" -- \
    "${BASH:-bash}" "$WORK/table.sh" | tr -d '\r'
}
# Not awk: a Mac's counts bytes.
widest() { python3 -c 'import sys; print(max((len(l.rstrip("\n")) for l in open(0, encoding="utf-8")), default=0))'; }

for cols in 60 80 100; do
  test_start "table_fits_${cols}_columns"
  out="$(on_terminal "$cols")"
  assert_true "(( $(widest <<<"$out") <= $cols ))" "no line is wider than the terminal"
  assert_contains "…" "$out" "the long cell says that it goes on"
  assert_contains "latest" "$out" "the column after it is there"
  assert_contains "~/x" "$out" "a short cell is whole"
done

# dot-ui and gum draw a frame around the cells, and dot-ui indents it by two.
mkdir -p "$WORK/programs"
cat >"$WORK/programs/dot-ui" <<'EOF'
#!/usr/bin/env python3
import sys
rows = [line.rstrip("\n").split("\x1f") for line in sys.stdin]
wide = [max(len(row[i]) for row in rows) for i in range(len(rows[0]))]
for row in rows:
    print("  │" + "│".join(f" {cell:<{n}} " for cell, n in zip(row, wide)) + "│")
EOF
printf '#!/bin/sh\necho "╭ a frame"\n' >"$WORK/programs/gum"
chmod +x "${WORK:?}/programs/dot-ui" "${WORK:?}/programs/gum"

test_start "framed_table_fits_the_terminal"
out="$(unset NO_COLOR && DOTFILES_NO_TUI=0 PATH="$WORK/programs:$PATH" on_terminal 80)"
assert_contains "│" "$out" "dot-ui draws it"
assert_true "(( $(widest <<<"$out") <= 80 ))" "no line is wider than the terminal"

test_start "screen_reader_gets_no_frame"
out="$(unset NO_COLOR && DOTFILES_ACCESSIBILITY=1 DOTFILES_NO_TUI=0 PATH="$WORK/programs:$PATH" on_terminal 80)"
assert_contains "24.14.0" "$out" "it gets the cells"
assert_equals "" "$(sed $'s,\x1b\\[[0-9;]*m,,g' <<<"$out" | LC_ALL=C grep -a '[^ -~]' || true)" "and only letters, not lines drawn with symbols"

test_start "table_that_fits_is_whole"
out="$(on_terminal 200)"
assert_contains "$LONG" "$out" "nothing is cut on a wide terminal"

test_start "table_is_whole_where_nothing_wraps"
assert_contains "$LONG" "$("${BASH:-bash}" "$WORK/table.sh")" "in a pipe"
assert_contains "$LONG" "$(DOTFILES_ACCESSIBILITY=1 on_terminal 60)" "for a screen reader"

# The banner over a command: its summary goes on under itself, whole words only.
cat >"$WORK/table.sh" <<EOF
source "$REPO_ROOT/lib/dot/sdk.sh"
DOT_COMMAND=ai DOTFILES_LOGO_PRINTED=1 dot_ui_command_banner "AI and Agents" ai
EOF

test_start "banner_wraps_its_summary_by_words"
out="$(on_terminal 32)"
assert_contains "  Summary        install, route
                 and run coding
                 agents" "$out" "each line starts under the first"
assert_true "(( $(widest <<<"$out") < 32 ))" "no line is as wide as the terminal"

test_start "banner_keeps_a_summary_that_fits"
assert_contains "install, route and run coding agents" "$(on_terminal 80)" "in one line"
assert_contains "install, route and run coding agents" "$(DOTFILES_ACCESSIBILITY=1 on_terminal 32)" "and for a screen reader"

test_start "banner_wraps_nothing_where_there_is_no_room"
assert_contains "install, route" "$(on_terminal 12)" "a very narrow terminal gets the plain line"

print_summary
