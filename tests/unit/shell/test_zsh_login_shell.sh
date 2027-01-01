#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# A zsh login shell with our four start files in place. ~/.zshenv sets ZDOTDIR,
# so zsh reads .config/zsh/.zprofile and not ~/.zprofile, which holds what
# docs/manual/03-reference/03-environment.md promises.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

ZSH_BIN="$(command -v zsh)" || {
  test_start "zsh_login_shell"
  test_skip "zsh is not installed"
  print_summary
  exit 0
}

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/zsh-login.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/.config/zsh"
cp "$REPO_ROOT/defaults/dot_zshenv" "$WORK/.zshenv"
cp "$REPO_ROOT/defaults/dot_config/zsh/dot_zshenv" "$WORK/.config/zsh/.zshenv"
cp "$REPO_ROOT/defaults/dot_config/zsh/dot_zprofile" "$WORK/.config/zsh/.zprofile"

# login SYSTEM: what a login shell says on it, with two of the places where
# Homebrew can be moved into this folder.
login() {
  sed -e "s/\$OSTYPE/$1/g" -e "s#/opt/homebrew#$WORK&#g" -e "s#/home/linuxbrew#$WORK&#g" \
    "$REPO_ROOT/defaults/dot_zprofile" >"$WORK/.zprofile"
  env -i HOME="$WORK" PATH=/usr/bin:/bin TERM=dumb "$ZSH_BIN" -lc \
    'print -r -- "$DOTFILES_OS|${HOMEBREW_PREFIX#$HOME}|${HOMEBREW_CELLAR#$HOME}|$HOMEBREW_NO_ANALYTICS"' 2>&1
}

test_start "a_login_without_homebrew_names_none"
if [[ -e /usr/local/bin/brew ]] || grep -qi microsoft /proc/version 2>/dev/null; then
  test_skip "this machine has Homebrew in /usr/local, or is a WSL"
else
  assert_equals "linux|||" "$(login linux-gnu)" "on Linux only the system is known"
fi

test_start "a_login_finds_the_homebrew_that_is_there"
mkdir -p "$WORK/opt/homebrew/bin" && : >"$WORK/opt/homebrew/bin/brew"
assert_equals "macos|/opt/homebrew|/opt/homebrew/Cellar|1" "$(login darwin24)" "on a Mac, with its telemetry off"
rm -rf "${WORK:?}/opt"
if [[ ! -e /usr/local/bin/brew ]]; then
  mkdir -p "$WORK/home/linuxbrew/.linuxbrew/bin" && : >"$WORK/home/linuxbrew/.linuxbrew/bin/brew"
  assert_contains "|/home/linuxbrew/.linuxbrew|/home/linuxbrew/.linuxbrew/Cellar|1" "$(login linux-gnu)" "and on Linux"
fi

test_start "a_login_leaves_the_completions_to_our_zshrc"
assert_equals "1" "$(env -i HOME="$WORK" PATH=/usr/bin:/bin TERM=dumb "$ZSH_BIN" -lc 'print -r -- "$skip_global_compinit"' 2>&1)" \
  "the /etc/zsh/zshrc of Ubuntu, which asks a question, skips its own"

print_summary
