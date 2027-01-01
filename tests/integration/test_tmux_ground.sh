#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# The desktop turns dark while tmux is open with our configuration. What runs
# in it hears of that, and the terminal is not asked for its ground without end,
# which tmux 3.6 (Ubuntu 26.04) invites to. The tmux is the one on PATH.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

for tool in tmux chezmoi python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    test_start "tmux_ground_needs_$tool"
    test_skip "$tool is not installed"
    echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
    exit 0
  fi
done

WORK="$(mktemp -d "${TMPDIR:-/tmp}/tmux-ground.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/home"
: >"$WORK/chezmoi.toml"
env -i HOME="$WORK/home" PATH="$PATH" \
  "$(command -v chezmoi)" --config "$WORK/chezmoi.toml" --source "$REPO_ROOT/defaults" \
  --persistent-state "$WORK/state.boltdb" execute-template \
  <"$REPO_ROOT/defaults/dot_config/tmux/tmux.conf.tmpl" >"$WORK/tmux.conf"

for kind in tells silent; do
  python3 "$REPO_ROOT/tests/framework/tmux_ground.py" tmux "$WORK/tmux.conf" "$kind" >"$WORK/$kind" &
done
wait

for kind in tells silent; do
  read -r asked quiet heard <"$WORK/$kind"
  test_start "a_program_in_tmux_hears_of_the_change_when_the_terminal_$kind"
  assert_equals "dark light" "$heard" "what it heard last in each turn ($(tmux -V))"
  test_start "the_terminal_is_not_asked_without_end_when_it_$kind"
  assert_equals "yes" "$([[ "$asked" -le 5 && "$quiet" -eq 0 ]] && echo yes || echo "no: $asked in a turn, $quiet after")" "a few questions for a turn, and none after"
done

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
