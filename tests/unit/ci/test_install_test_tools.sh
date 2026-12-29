#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091
# tools/ci/install-test-tools.sh, with a stand-in for brew: each command of
# its list ends up on PATH and nothing else of Homebrew does; one that is
# missing fails the job; a failed download is tried again.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

INSTALL="$REPO_ROOT/tools/ci/install-test-tools.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-test-tools.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
# The system's own commands and nothing else: this computer may have the tools.
mkdir -p "$WORK/system"
for tool in bash env sort sleep mkdir ln cat chmod grep; do ln -s "$(type -P "$tool")" "$WORK/system/$tool"; done

# brew install FORMULA...: makes the commands of $COMMANDS, and python3; fails
# as often as $FAILS says.
cat >"$WORK/brew" <<'EOF'
#!/usr/bin/env bash
[[ "$1" != --prefix ]] || { echo "$WORK/prefix"; exit 0; }
echo "$*" >>"$WORK/calls"
[[ "$(grep -c . "$WORK/calls")" -gt "${FAILS:-0}" ]] || exit 1
mkdir -p "$WORK/prefix/bin"
for command in $COMMANDS python3; do
  echo '#!/bin/sh' >"$WORK/prefix/bin/$command"
  chmod +x "$WORK/prefix/bin/$command"
done
EOF
chmod +x "$WORK/brew"
ALL="age age-keygen bat fd delta gitleaks luacheck mandoc minisign mise nvim nu rg ruff shfmt tmux"

# install_tools [NAME=VALUE...] [-- ARG...]: a run from nothing; OUT, RC, and
# LINKS, the commands that went on PATH.
install_tools() {
  local -a vars=()
  while (($#)) && [[ "$1" != -- ]]; do vars+=("$1") && shift; done
  (($# == 0)) || shift
  rm -rf "${WORK:?}/prefix" "$WORK/runner" "$WORK/calls" "$WORK/path"
  mkdir "$WORK/runner"
  RC=0
  OUT="$(env PATH="$WORK/system" WORK="$WORK" COMMANDS="$ALL" LINUXBREW="$WORK/brew" RUNNER_TEMP="$WORK/runner" \
    GITHUB_PATH="$WORK/path" RETRY_SECONDS=0 ${vars[@]+"${vars[@]}"} bash "$INSTALL" "$@" 2>&1)" || RC=$?
  LINKS="$(ls "$WORK/runner/test-tools" 2>/dev/null | tr '\n' ' ')"
}

test_start "each_tool_goes_on_path_and_nothing_else"
install_tools
assert_equals "0" "$RC" "exits 0: $OUT"
assert_equals "$(tr ' ' '\n' <<<"$ALL" | sort | tr '\n' ' ')" "$(tr ' ' '\n' <<<"${LINKS% }" | sort | tr '\n' ' ')" "one link each, and no python3"
assert_equals "$WORK/runner/test-tools" "$(cat "$WORK/path")" "the folder is on PATH for the next steps"
assert_equals "1" "$(grep -o 'neovim' "$WORK/calls" | grep -c .)" "asked for by the formula's name"
assert_equals "1" "$(tr ' ' '\n' <"$WORK/calls" | grep -cx age)" "one with two commands is asked for once"

test_start "more_tools_can_be_named"
install_tools COMMANDS="$ALL fish" -- fish
assert_equals "0" "$RC" "exits 0"
assert_contains "fish" "$LINKS" "it is there too"

test_start "a_missing_tool_fails_the_job"
install_tools COMMANDS="${ALL/nvim /}"
assert_equals "1" "$RC" "exits 1"
assert_contains "::error::nvim is not installed" "$OUT" "and names it"

test_start "a_failed_download_is_tried_again"
install_tools FAILS=2
assert_equals "0" "$RC" "the third attempt counts"
assert_equals "3" "$(grep -c . "$WORK/calls")" "after two that failed"
install_tools FAILS=9
assert_equals "1" "$RC" "three failures end it"

test_start "no_homebrew_is_an_error"
install_tools LINUXBREW="$WORK/none"
assert_equals "1" "$RC" "exits 1"
assert_contains "Homebrew is not on this runner" "$OUT" "and says so"

print_summary
