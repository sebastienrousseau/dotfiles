#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# A test run from the developer's tmux talks to a tmux server of the tests,
# not to theirs: tmux takes the one named in TMUX, else the one in TMUX_TMPDIR.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FRAMEWORK="$SCRIPT_DIR/../../framework/assertions.sh"
source "$FRAMEWORK"

test_start "a_test_has_a_tmux_server_of_its_own"
seen="$(env -u TMUX_TMPDIR TMUX=/tmp/tmux-1/default,1,0 TMUX_PANE=%0 bash -c \
  'source "$1"; printf "%s|%s|%s" "${TMUX:-}" "${TMUX_PANE:-}" "${TMUX_TMPDIR:-}"' _ "$FRAMEWORK")"
assert_equals "||/tmp/dotfiles-test-tmux-$(id -u)" "$seen" "in a folder of the tests"
assert_dir_exists "${seen#||}" "which exists, or tmux would use its usual one"

test_summary
