#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # code for the shell under test
# Ctrl-C while the steps are drawn stops dot-ui with the script. A shell starts
# a background program with SIGINT ignored, so dot-ui went on after the script
# had stopped, saw its input end, and closed the list with a green "Done".
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 401)); then
  echo "SKIP: this bash draws no live steps (_ui_steps_rich_ok)"
  echo "RESULTS:0:0:0"
  exit 0
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-steps.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir "$WORK/bin"
printf '#!/bin/sh\nkill -INT $$\necho survived\n' >"$WORK/bin/dot-ui"
chmod +x "${WORK:?}/bin/dot-ui"

test_start "ctrl_c_reaches_the_program_that_draws"
# As in a terminal: a test runner in the background passes SIGINT on ignored,
# and no shell can undo that for itself.
unignored='import os, signal, sys; signal.signal(signal.SIGINT, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])'
out="$(PATH="$WORK/bin:$PATH" python3 -c "$unignored" "$BASH" -c '
  source "$1/lib/dot/ui.sh"
  source "$1/lib/dot/ui-steps.sh"
  trap "echo caller" INT
  _ui_steps_connect "$2/events" || exit 3
  wait "$_UI_STEPS_PID"
  echo "status $?"
  trap -p INT
' steps "$REPO_ROOT" "$WORK" 2>&1)"
assert_equals "status 130
trap -- 'echo caller' SIGINT" "$out" "it stops, and the script keeps its own handler"

print_summary
