#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2016
# What dot saves at each start changes nothing else: lib/dot/ui.sh loads the
# step-runner and the tables on first use, from wherever the caller is by then,
# and lib/dot/names.sh searches the command table as bytes and puts the
# character set back.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CACHE="$(mktemp -d "${TMPDIR:-/tmp}/dot-start.XXXXXX")"
trap 'rm -rf "${CACHE:?}"' EXIT

# The system's bash too: macOS has 3.2 there.
for shell in "$BASH" /bin/bash; do
  test_start "steps_and_tables_load_on_first_use"
  out="$(cd "$REPO_ROOT/lib" && env -u _DOT_LIB_UI_LOADED DOTFILES_NO_TUI=1 NO_COLOR=1 "$shell" -c '
    set -euo pipefail
    source dot/ui.sh
    echo "loaded=${_UI_STEPS_ACTIVE-no}${_UI_TABLE_ROWS-no}"
    cd /
    ui_steps_begin "a title" pulse
    ui_step one "Step one" ok "well done"
    ui_steps_end "the end"
    ui_table_begin Name Status
    ui_table_add ripgrep "in place"
    ui_table_end
    echo "loaded=$_UI_STEPS_ACTIVE"' 2>&1)"
  assert_equals 0 $? "$shell runs both from another directory"
  assert_contains "loaded=nono" "$out" "nothing of them is there before"
  assert_contains "Step one" "$out" "a step is shown"
  assert_contains "well done" "$out" "with its note"
  assert_contains "ripgrep" "$out" "and a table row"
  assert_contains "loaded=0" "$out" "and the libraries are there after"

  test_start "a_lookup_puts_the_character_set_back"
  utf8="$(locale -a 2>/dev/null | grep -iE '^(C|en_US)\.utf-?8$' | head -n 1)"
  out="$(LC_ALL="${utf8:-C}" "$shell" -c '
    before="é" before=${#before}
    _DOT_SRC=$1 VERSION=0
    XDG_CACHE_HOME=$2
    source "$1/lib/dot/names.sh"
    _dot_record dom doctor && echo "found"
    after="é"
    echo "same=$((${#after} == before)) LC_ALL=$LC_ALL"' lookup "$REPO_ROOT" "$CACHE" 2>&1)"
  assert_contains "found" "$out" "$shell finds a command"
  assert_contains "same=1 LC_ALL=${utf8:-C}" "$out" "and counts characters as it did before"
done

print_summary
