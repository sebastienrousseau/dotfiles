#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# DOTFILES_AI in every shell: on by default, and a value the user set stays.
# The start-up files once set it to 1 whatever it was, so the README's
# DOTFILES_AI=0 did nothing.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-ai-switch.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home/.config"
: >"$WORK/chezmoi.toml"
cp "$REPO_ROOT/defaults/dot_zshenv" "$WORK/home/.zshenv"
cp "$REPO_ROOT/defaults/dot_profile" "$WORK/home/.profile"

# clean [NAME=VALUE...] COMMAND...: COMMAND in a new, empty environment.
clean() {
  env -i HOME="$WORK/home" USER=tester TERM=dumb PATH="$PATH" "$@" 2>/dev/null
}

# switch_line FILE: the lines of a template that set DOTFILES_AI, rendered.
switch_line() {
  clean chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT" --persistent-state "$WORK/state" \
    execute-template <"$REPO_ROOT/defaults/$1" | grep '^[^#]*DOTFILES_AI'
}

# both NAME COMMAND...: what COMMAND prints with the switch unset, and with 0.
both() {
  local name="$1"
  shift
  test_start "${name}_keeps_the_ai_switch_the_user_set"
  assert_equals "1 0" "$(clean "$@" | tail -1) $(clean DOTFILES_AI=0 "$@" | tail -1)" "unset is 1, 0 stays 0"
}

# shellcheck disable=SC2016 # each shell expands its own
{
  both login_shell sh -c '. "$HOME/.profile"; echo "$DOTFILES_AI"'
  ! command -v zsh >/dev/null || both zsh zsh -c 'echo "$DOTFILES_AI"'
  # The rest is in templates, which chezmoi renders.
  has() { command -v chezmoi >/dev/null && "$@" >/dev/null 2>&1; }
  ! has fish --version ||
    both fish fish --no-config -c "$(switch_line dot_config/fish/conf.d/env.fish.tmpl)"$'\n''echo $DOTFILES_AI'
  ! has nu --version ||
    both nu nu --no-config-file -c "$(switch_line dot_config/nushell/env.nu.tmpl)"$'\n''print $env.DOTFILES_AI'
  ! has pwsh --version ||
    both pwsh pwsh -NoProfile -Command \
      "$(switch_line dot_config/powershell/Microsoft.PowerShell_profile.ps1.tmpl)"$'\n''$env:DOTFILES_AI'
}

# install.sh's own apply, that one function, with a chezmoi that says what it got.
# shellcheck disable=SC2016
both installer bash -c 'chezmoi() { echo "$DOTFILES_AI"; }; DOTFILES_APPLY_UMASK=022; eval "$1"; chezmoi_apply' _ \
  "$(awk '/^chezmoi_apply\(\) \{/, /^\}/' "$REPO_ROOT/install.sh")"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
