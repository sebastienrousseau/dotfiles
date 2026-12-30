#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2034
# Assertion library for shell tests
# Provides a comprehensive set of assertion functions for testing shell scripts
#
# Security note: This file uses eval to execute test commands and conditions.
# This is intentional and necessary for the test assertion framework to work.
# These functions are only used in test code and should never be called with
# untrusted input. All eval calls carry a shellcheck disable directive.

# Re-source guard: re-sourcing would reset the TESTS_* counters mid-run.
[[ "${_DOT_LIB_ASSERTIONS_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_ASSERTIONS_LOADED=1

TESTS_RUN=0
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_SKIPPED=0
CURRENT_TEST=""

# Hermetic defaults: the developer's own shell toggles must not change what
# the code under test does. DOTFILES_AI=1 exported by an interactive shell
# made every rollback test call the real `dot ai claude`. A test that
# exercises one of these sets it explicitly after sourcing this file.
# DOTFILES_DIR is the shell's own checkout (00-core-paths.sh exports it):
# test_runner.sh drops it, and so must a test file run on its own.
unset DOTFILES_AI DOTFILES_DIR
# Nor what the dev container sets, or that the suite runs in a container: a
# test of a terminal took it for a session nobody answers.
unset DOTFILES_NONINTERACTIVE DOTFILES_PROFILE CODESPACES REMOTE_CONTAINERS
export DOTFILES_CONTAINER=0
# Nor which terminal it was started from: a CI runner has none, or a dumb one,
# which gets no colour. A test of a dumb terminal says so.
[[ "${TERM:-dumb}" != dumb ]] || export TERM=xterm
# Agents run in a sandbox unless told otherwise. The stand-ins of a test about
# something else write their logs outside it, and need no bubblewrap here:
# test_agent_sandbox.sh takes this away again.
export DOT_AGENT_SANDBOX=off
# Nor may the developer's XDG base directories. A test that sandboxed only
# HOME still passed an exported XDG_CACHE_HOME through, and prewarm.sh wrote
# shell init caches carrying the test's PATH into the real ~/.cache. With
# these unset, code resolves them from the HOME the test sets, as on CI
# runners, which export none; a test that needs one sets it after sourcing.
unset XDG_CACHE_HOME XDG_DATA_HOME XDG_CONFIG_HOME XDG_STATE_HOME XDG_RUNTIME_DIR
# ZDOTDIR the same way: with it inherited, a `zsh -i` under a sandboxed HOME
# (prewarm.sh starts one) loaded the developer's whole interactive config.
unset ZDOTDIR
# And the developer's SSH agent. Theirs may be Secretive, which signs only
# after a Touch ID prompt, and their git config signs every commit: a test's
# fixture commit then waited on a prompt nobody saw until its timeout (the
# push script exports that socket). CI runners have no agent; a test that
# needs one starts or names its own.
unset SSH_AUTH_SOCK
# And their tmux server: a test that started an agent left its session there.
# In /tmp, as the path of a socket has to be short; tmux goes back to its
# usual folder when this one does not exist.
unset TMUX TMUX_PANE
export TMUX_TMPDIR="/tmp/dotfiles-test-tmux-$(id -u)"
mkdir -p -m 700 "$TMUX_TMPDIR"
# A test run from a hook in a linked worktree must not write into the real
# repository; see git_env.sh.
# shellcheck source=git_env.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/git_env.sh"
# Hermetic mise: mise shims (e.g. python3) executed in isolated test sandboxes
# where HOME is redirected must not prompt or fail on untrusted host configs.
export MISE_YES=1
# Real binaries, not mise shims, and no auto-install; see mise_env.sh.
# shellcheck source=mise_env.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/mise_env.sh"
# A home folder that is thrown away, for a test file run by hand as well.
# shellcheck source=home_env.sh disable=SC1091
source "$(dirname "${BASH_SOURCE[0]}")/home_env.sh"
dot_test_home_rerun "$@"
# Headless test execution: no test may open browser windows, GUI editors,
# terminal sessions, Finder windows, or desktop notifications.
export DOT_OPENER=true
export BROWSER=true
export EDITOR=true
export VISUAL=true
export GIT_EDITOR=true

# Hermetic shims directory: prevent tests from spawning GUI apps on the host.
_hermetic_bin_dir="${TMPDIR:-/tmp}/dotfiles-hermetic-bin"
mkdir -p "$_hermetic_bin_dir"

for _shim_name in open xdg-open osascript; do
  if [[ ! -x "$_hermetic_bin_dir/$_shim_name" ]]; then
    printf '#!/bin/sh\nexit 0\n' >"$_hermetic_bin_dir/$_shim_name"
    chmod +x "$_hermetic_bin_dir/$_shim_name"
  fi
done
unset _shim_name

case ":$PATH:" in
  *":$_hermetic_bin_dir:"*) ;;
  *) export PATH="$_hermetic_bin_dir:$PATH" ;;
esac

# Hermetic python: when python3 on PATH is inaccessible or broken (e.g. mise shim
# executed in a sandboxed subshell), prepend a working python3 interpreter to PATH.
if ! python3 -c "pass" >/dev/null 2>&1; then
  for _hermetic_py in /opt/homebrew/bin/python3 /usr/bin/python3; do
    if "$_hermetic_py" -c "pass" >/dev/null 2>&1; then
      ln -sfn "$_hermetic_py" "$_hermetic_bin_dir/python3"
      break
    fi
  done
  unset _hermetic_py
fi

# Run a command with a time limit on GNU and BSD/macOS hosts. macOS does not
# ship GNU timeout, so use gtimeout when available and Perl's alarm otherwise.
run_with_timeout() {
  local seconds="$1"
  shift

  # Bound the command AND everything it spawns.
  #
  # Killing only the direct child is not enough. A grandchild inherits the
  # caller's stdout, so when the caller captured output with `$( )` — as
  # test_test_framework_invariants.sh does around whole suites — the capture
  # blocks until that grandchild exits, however long the timeout was. Measured:
  # a 3-second timeout against a script that backgrounds `sleep 60` returned
  # on time but the capture took the full 60s; against a longer sleep it simply
  # never returned. Neither GNU `timeout` nor the old `perl alarm; exec` form
  # prevents this, because both signal one process.
  #
  # perl gives us fork + setsid + kill-the-group portably. macOS ships no
  # setsid(1), so a shell-only version of this is not available on both
  # platforms. The group is killed on timeout AND after a normal exit, since
  # the stranded-writer problem happens either way.
  #
  # Exit codes match GNU timeout: 124 on expiry, 128+N when signalled,
  # otherwise the command's own status. scripts and helpers in this repo
  # (tests/framework/coverage_helpers.sh) already treat 124 as "timed out".
  if command -v perl >/dev/null 2>&1; then
    perl -e '
      use POSIX qw(setsid);
      my $secs = shift @ARGV;
      my $pid  = fork();
      die "run_with_timeout: fork failed: $!\n" unless defined $pid;
      if ($pid == 0) {
        setsid();
        exec { $ARGV[0] } @ARGV;
        exit 127;
      }
      my $timed_out = 0;
      $SIG{ALRM} = sub { $timed_out = 1; kill("KILL", -$pid); };
      alarm($secs);
      my $reaped;
      do { $reaped = waitpid($pid, 0); } while ($reaped == -1 && $!{EINTR});
      my $status = $?;
      alarm(0);
      kill("KILL", -$pid);
      exit(124) if $timed_out;
      exit($status & 127 ? 128 + ($status & 127) : $status >> 8);
    ' "$seconds" "$@"
    return $?
  fi

  local timeout_bin
  timeout_bin="$(type -P timeout || true)"
  if [[ -z "$timeout_bin" ]]; then
    timeout_bin="$(type -P gtimeout || true)"
  fi
  if [[ -n "$timeout_bin" ]]; then
    "$timeout_bin" "$seconds" "$@"
  else
    "$@"
  fi
}

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m'

# No `timeout` shim. A shell function named timeout looked like the real
# command to `command -v`, yet `env`, `xargs` and child shells could not
# run it (rc 127), and its fallback dropped the limit. It also hid code
# that needs timeout(1), which macOS before 27 does not ship. Tests bound
# a command with run_with_timeout, and use path_without to run code as on
# a host that lacks a command.

# path_without DIR NAME...: fill DIR with links to every command on PATH
# except the named ones, and print DIR. PATH="$(path_without "$tmp/bin"
# timeout gtimeout)" runs code as on stock macOS before 27, on any host.
path_without() {
  local dir="$1" d f n
  shift
  local skip=" $* "
  local -a dirs
  IFS=: read -ra dirs <<<"$PATH"
  mkdir -p "$dir"
  for d in "${dirs[@]}"; do
    [[ -d "$d" ]] || continue
    for f in "$d"/*; do
      n="${f##*/}"
      [[ -x "$f" && ! -d "$f" && ! -e "$dir/$n" ]] || continue
      [[ "$skip" == *" $n "* ]] && continue
      ln -s "$f" "$dir/$n"
    done
  done
  printf '%s\n' "$dir"
}

# Start a new test case
# Name asked for by every test file.
test_start() {
  CURRENT_TEST="$1"
  ((TESTS_RUN++)) || true
}

# Assert two values are equal
assert_equals() {
  local expected="$1" actual="$2" msg="${3:-values should be equal}"
  if [[ "$expected" == "$actual" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    printf '%b\n' "    Expected: '$expected'"
    printf '%b\n' "    Actual:   '$actual'"
    return 1
  fi
}

# Assert two values are not equal
assert_not_equals() {
  local unexpected="$1" actual="$2" msg="${3:-values should differ}"
  if [[ "$unexpected" != "$actual" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    printf '%b\n' "    Unexpected: '$unexpected'"
    printf '%b\n' "    Actual:     '$actual'"
    return 1
  fi
}

# Assert a command exits with expected code
assert_exit_code() {
  local expected="$1"
  shift
  local cmd="$*"
  local actual

  # Save the caller's errexit state rather than assuming it was on.
  # This unconditionally ran `set -e` on the way out, which switched
  # errexit ON for suites that deliberately run without it (the
  # assert_* helpers return non-zero on failure, so `set -e` would
  # abort the suite at the first failed assertion instead of tallying
  # it). The leak meant the next command that legitimately returned
  # non-zero — `files=$(rg ...)` with no matches, say — killed the
  # suite between test_start and its assertion, leaving
  # RUN != PASSED+FAILED and tripping the framework-invariant check.
  local _had_errexit=0
  case "$-" in
    *e*) _had_errexit=1 ;;
  esac

  set +e
  # shellcheck disable=SC2086
  eval "$cmd" </dev/null >/dev/null 2>&1
  actual=$?
  ((_had_errexit)) && set -e

  assert_equals "$expected" "$actual" "exit code for: $cmd"
}

# Assert command output contains expected string
assert_output_contains() {
  local needle="$1"
  shift
  local cmd="$*"
  local output
  # shellcheck disable=SC2086
  output=$(eval "$cmd" 2>&1) || true
  if [[ "$output" == *"$needle"* ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: output contains '$needle'"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: output should contain '$needle'"
    printf '%b\n' "    Actual output: $output"
    return 1
  fi
}

# Assert command output does NOT contain a string
assert_output_not_contains() {
  local needle="$1"
  shift
  local cmd="$*"
  local output
  # shellcheck disable=SC2086
  output=$(eval "$cmd" 2>&1) || true
  if [[ "$output" != *"$needle"* ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: output does not contain '$needle'"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: output should not contain '$needle'"
    printf '%b\n' "    Actual output: $output"
    return 1
  fi
}

# Assert command output matches regex pattern
assert_output_matches() {
  local pattern="$1"
  shift
  local cmd="$*"
  local output
  # shellcheck disable=SC2086
  output=$(eval "$cmd" 2>&1) || true
  if [[ "$output" =~ $pattern ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: output matches pattern '$pattern'"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: output should match pattern '$pattern'"
    printf '%b\n' "    Actual output: $output"
    return 1
  fi
}

# Assert file exists
assert_file_exists() {
  local file="$1" msg="${2:-file should exist}"
  if [[ -f "$file" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg ($file not found)"
    return 1
  fi
}

# Assert file does not exist
assert_file_not_exists() {
  local file="$1" msg="${2:-file should not exist}"
  if [[ ! -f "$file" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg ($file exists)"
    return 1
  fi
}

# Assert directory exists
assert_dir_exists() {
  local dir="$1" msg="${2:-directory should exist}"
  if [[ -d "$dir" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg ($dir not found)"
    return 1
  fi
}

# Assert directory does not exist
assert_dir_not_exists() {
  local dir="$1" msg="${2:-directory should not exist}"
  if [[ ! -d "$dir" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg ($dir exists)"
    return 1
  fi
}

# Assert a condition is true
assert_true() {
  local condition="$1" msg="${2:-condition should be true}"
  # shellcheck disable=SC2086
  if eval "$condition"; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    return 1
  fi
}

# Assert a condition is false
assert_false() {
  local condition="$1" msg="${2:-condition should be false}"
  # shellcheck disable=SC2086
  if ! eval "$condition"; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    return 1
  fi
}

# Assert string is empty
assert_empty() {
  local value="$1" msg="${2:-value should be empty}"
  if [[ -z "$value" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    printf '%b\n' "    Actual: '$value'"
    return 1
  fi
}

# Assert string is not empty
assert_not_empty() {
  local value="$1" msg="${2:-value should not be empty}"
  if [[ -n "$value" ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    return 1
  fi
}

# Assert file contains text (uses fixed-string matching for safety)
assert_file_contains() {
  local file="$1" needle="$2" msg="${3:-file should contain text}"
  if [[ -z "$file" ]]; then
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg (no file path provided)"
    return 1
  fi
  if [[ -f "$file" ]] && grep -qF -- "$needle" "$file"; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    return 1
  fi
}

# Assert string contains a substring
assert_contains() {
  local needle="$1" actual="$2" msg="${3:-string should contain substring}"
  if [[ "$actual" == *"$needle"* ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    printf '%b\n' "    Expected to contain: '$needle'"
    printf '%b\n' "    Actual string:      '$actual'"
    return 1
  fi
}

# Assert string does not contain a substring
assert_not_contains() {
  local needle="$1" actual="$2" msg="${3:-string should not contain substring}"
  if [[ "$actual" != *"$needle"* ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $msg"
    return 0
  else
    ((TESTS_FAILED++)) || true
    printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $msg"
    printf '%b\n' "    Expected not to contain: '$needle'"
    printf '%b\n' "    Actual string:           '$actual'"
    return 1
  fi
}

# Print test summary
# test_skip <what is missing>: the current test, or a part of it, does not run
# here. A skip is not a pass, so it has a counter of its own and touches
# neither of the others. Say only what is missing, in words that do not change
# from run to run: tools/ci/check-test-skips.sh fails CI on a reason that
# tests/allowed-skips.tsv does not have for that system.
# Name asked for by every test file.
test_skip() {
  TESTS_SKIPPED=$((TESTS_SKIPPED + 1))
  printf 'SKIP: %s%s\n' "$1" "${CURRENT_TEST:+ [$CURRENT_TEST]}"
}

print_summary() {
  local total_assertions=$((TESTS_PASSED + TESTS_FAILED))
  echo ""
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  printf '%b\n' "Test cases: $TESTS_RUN | Assertions: $total_assertions"
  printf '%b\n' "${GREEN}Passed: $TESTS_PASSED${NC}"
  printf '%b\n' "${RED}Failed: $TESTS_FAILED${NC}"
  echo "Skipped: $TESTS_SKIPPED"
  echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
  # Output machine-readable results for test_runner.sh (assertions are the unit of pass/fail)
  echo "RESULTS:$total_assertions:$TESTS_PASSED:$TESTS_FAILED"

  if [[ $TESTS_FAILED -gt 0 ]]; then
    return 1
  fi
  return 0
}

# Alias for print_summary
# Name asked for by every test file.
test_summary() {
  print_summary
}
