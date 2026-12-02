#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

TEST_SCRIPT="$REPO_ROOT/scripts/ops/prewarm.sh"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

test_start "prewarm_exists"
assert_file_exists "$TEST_SCRIPT" "prewarm.sh should exist"

# starship prints its init; zoxide fails and atuin prints nothing. Only the
# first is cached, per shell; the others leave no file behind.
test_start "prewarm_caches_tool_init_output"
prewarm_bin="$DOTFILES_COV_TMPDIR/prewarm-bin"
mkdir -p "$prewarm_bin"
printf '#!/usr/bin/env bash\necho "starship $*"\n' >"$prewarm_bin/starship"
printf '#!/usr/bin/env bash\nexit 1\n' >"$prewarm_bin/zoxide"
printf '#!/usr/bin/env bash\nexit 0\n' >"$prewarm_bin/atuin"
chmod +x "$prewarm_bin/starship" "$prewarm_bin/zoxide" "$prewarm_bin/atuin"
prewarm_rc=0
XDG_RUNTIME_DIR="$DOTFILES_COV_TMPDIR" PATH="$prewarm_bin:$DOTFILES_COV_TMPDIR/bin:/usr/bin:/bin" \
  bash "$TEST_SCRIPT" >/dev/null 2>&1 || prewarm_rc=$?
assert_equals "0" "$prewarm_rc" "prewarm exits 0"
assert_equals "starship init zsh" "$(cat "$XDG_CACHE_HOME/zsh/starship-init.zsh" 2>&1)" "zsh init cached"
assert_equals "starship init nu" "$(cat "$XDG_CACHE_HOME/nushell/starship.nu" 2>&1)" "nushell init cached"
assert_equals "" "$(find "$XDG_CACHE_HOME" -name 'zoxide*' 2>/dev/null)" "a failing tool leaves no file"
assert_equals "" "$(find "$XDG_CACHE_HOME" -name 'atuin*' 2>/dev/null)" "empty output is not cached"
assert_equals "" "$(find "$XDG_DATA_HOME/zsh/completions" -name '_atuin' 2>/dev/null)" "an empty completion is not written"

# A host tool that never answers must not stall prewarm (or the test suite
# that runs it): each call is bounded, the hung one is skipped and the rest
# are still cached. starship, mise's zsh warm-up and its completion all hang.
test_start "prewarm_bounds_a_hanging_tool"
hang_bin="$DOTFILES_COV_TMPDIR/hang-bin"
mkdir -p "$hang_bin"
for t in starship mise zsh; do printf '#!/bin/sh\nsleep 60\n' >"$hang_bin/$t"; done
printf '#!/bin/sh\necho "zoxide $*"\n' >"$hang_bin/zoxide"
chmod +x "$hang_bin"/*
rm -rf "$XDG_CACHE_HOME"
source "$REPO_ROOT/lib/dot/probe.sh"
hang_start=$SECONDS
hang_rc=0
XDG_RUNTIME_DIR="$DOTFILES_COV_TMPDIR" PATH="$hang_bin:/usr/bin:/bin" DOTFILES_PREWARM_TIMEOUT=1 \
  dot_bounded 40 bash "$TEST_SCRIPT" >/dev/null 2>&1 </dev/null || hang_rc=$?
assert_equals "0" "$hang_rc" "prewarm exits 0 (124 means it was still stuck after 40s)"
assert_true "(( SECONDS - hang_start < 25 ))" "prewarm finishes within its per-call limits"
assert_equals "zoxide init zsh" "$(cat "$XDG_CACHE_HOME/zsh/zoxide-init.zsh" 2>&1)" "a working tool after a hung one is still cached"
assert_equals "" "$(find "$XDG_CACHE_HOME" -name 'starship*' 2>/dev/null)" "the hung tool leaves no file"
assert_equals "" "$(find "$XDG_DATA_HOME/zsh/completions" -name '_mise*' 2>/dev/null)" "a hung completion leaves no file"

# Slice 2: drive real line coverage of the script under test
cov_exercise_script "$TEST_SCRIPT"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
