#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# The shells ask for a locale that the machine has. Ubuntu's server images come
# without en_GB.UTF-8, and with LC_ALL set to that, every bash and perl that was
# started from zsh printed a warning. LOCPATH hides the locales of a glibc
# machine; a Mac does not read it and has them all, so nothing may warn there.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/dot-locale.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/home" "$WORK/none" "$WORK/plain"
: >"$WORK/chezmoi.toml"
plain="$(find /usr/lib/locale /usr/lib/locales -maxdepth 1 -name 'C.utf8' 2>/dev/null | head -n 1)"
[[ -z "$plain" ]] || cp -R "$plain" "$WORK/plain/"

# in_shell LOCALES SHELL...: the locale it exports, then what a bash that it
# starts prints.
in_shell() {
  local places="$1"
  shift
  env -i HOME="$WORK/home" PATH="$PATH" LOCPATH="$places" "$@" 2>"$WORK/other" | tail -n 1
  cat "$WORK/other"
}
# has LOCALES NAME: whether the machine has that locale there.
has() { [[ "$(LOCPATH="$1" LC_ALL="$2" locale charmap 2>/dev/null)" == UTF-8 ]]; }
says='printf "%s\n" "$LC_ALL $LANG" && bash -c :'

shells=()
test_start "a_login_shell_asks_for_no_locale_that_is_missing"
shells=(bash -c "source '$REPO_ROOT/defaults/dot_profile' >/dev/null 2>&1; $says")
got="$(in_shell "$WORK/none" "${shells[@]}")"
assert_not_contains "warning" "$got" "a bash that starts there is silent"
if ! has "$WORK/none" en_US.UTF-8 && has "$WORK/plain" C.UTF-8; then
  assert_equals "C.UTF-8 en_US.UTF-8" "$(in_shell "$WORK/plain" "${shells[@]}")" "it takes the one with the same letters"
fi

if command -v chezmoi >/dev/null 2>&1 && command -v zsh >/dev/null 2>&1; then
  test_start "zsh_asks_for_no_locale_that_is_missing"
  HOME="$WORK/home" chezmoi --config "$WORK/chezmoi.toml" --source "$REPO_ROOT" execute-template \
    <"$REPO_ROOT/defaults/dot_config/zsh/rc.d/10-env.zsh.tmpl" >"$WORK/env.zsh"
  shells=(zsh -fc "source '$WORK/env.zsh'; $says")
  assert_not_contains "warning" "$(in_shell "$WORK/none" "${shells[@]}")" "a bash that starts there is silent"
  if ! has "$WORK/none" en_GB.UTF-8 && has "$WORK/plain" C.UTF-8; then
    assert_equals "C.UTF-8 C.UTF-8" "$(in_shell "$WORK/plain" "${shells[@]}")" "it takes the one with the same letters"
  fi
  if has "" en_GB.UTF-8; then
    assert_equals "en_GB.UTF-8 en_GB.UTF-8" "$(in_shell "" "${shells[@]}")" "and its own where that is there"
  fi
else
  test_skip "chezmoi or zsh is not installed"
fi

print_summary
