#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Smoke tests to quickly verify toolchain health after installation/updates.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/sdk.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=check-cmd.sh
source "$SCRIPT_DIR/check-cmd.sh" # check_cmd
# shellcheck disable=SC2034 # check_cmd reads it
_DOT_MISE_ONCE=1
ui_init

ui_header "Dotfiles Smoke Tests"

declare -i passed=0
declare -i failed=0
# check_cmd() is provided by lib/dot/utils.sh

# verify_cmd <command> <what its version says>
verify_cmd() {
  local cmd="$1" expected_output="$2" output

  # A missing tool is a recorded failure, not an abort: this file runs
  # under `set -e`, and returning 1 here used to end the run at the first
  # absent tool with no summary and no exit status of its own.
  if ! check_cmd "$cmd"; then
    ui_fail "$cmd" "not found"
    failed+=1
    return 0
  fi

  # shellcheck disable=SC2015
  output=$($cmd --version 2>&1 || $cmd version 2>&1 || true)
  if grep -q "$expected_output" <<<"$output"; then
    ui_ok "$cmd"
    passed+=1
  else
    ui_fail "$cmd" "output mismatch"
    failed+=1
  fi
}

# Core utilities
verify_cmd "git" "git version"
verify_cmd "zsh" "zsh"
verify_cmd "chezmoi" "chezmoi version"

# Rust Toolchain / Frontier
verify_cmd "rg" "ripgrep"
verify_cmd "bat" "bat"
verify_cmd "eza" "eza"
verify_cmd "zoxide" "zoxide"
verify_cmd "zellij" "zellij"
verify_cmd "shfmt" "3."

# Process management
verify_cmd "pueue" "pueue"

# AI Tools
# Prevent sgpt from prompting for a key by piping empty string
export OPENAI_API_KEY="sk-placeholder-for-testing"
verify_cmd "sgpt" "ShellGPT"
verify_cmd "copilot" "copilot"

echo ""
if [[ $failed -eq 0 ]]; then
  ui_ok "All $passed tests passed"
else
  ui_fail "$failed failed" "$passed passed"
  exit 1
fi
