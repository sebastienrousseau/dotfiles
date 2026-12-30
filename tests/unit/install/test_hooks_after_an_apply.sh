#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# Four small scripts that chezmoi starts after an apply, rendered and run in an
# empty home with stand-ins: the copy of Ghostty's settings on a Mac, the alias
# cache of fish, the timer of the mirror, and the compiled zsh completions.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/host_path.sh"

if ! command -v chezmoi >/dev/null 2>&1; then
  test_start "hooks_after_an_apply"
  test_skip "chezmoi is not installed"
  print_summary
  exit 0
fi

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/hooks-after.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/render" "$WORK/bin"
SYS="$(host_path_without "$WORK/sys" fish zsh systemctl)"

# hook NAME SYSTEM: render it into $WORK/run.sh, and begin with an empty home.
hook() {
  sed -e "s/\.chezmoi\.os/\"$2\"/g" -e 's/\.features\.corral_gitea_mirror/true/' "$REPO_ROOT/defaults/$1.sh.tmpl" >"$WORK/hook.tmpl"
  HOME="$WORK/render" chezmoi --source "$REPO_ROOT/defaults" execute-template <"$WORK/hook.tmpl" >"$WORK/run.sh"
  rm -rf "${WORK:?}/bin" "${WORK:?}/home"
  mkdir -p "$WORK/bin" "$WORK/home"
}

# stub NAME: a command that records its words, then runs its stdin.
stub() {
  { printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\n' "$1" "$WORK" && cat; } >"${WORK:?}/bin/$1"
  chmod +x "${WORK:?}/bin/$1"
}

# run [VAR=value...]: sets OUT, RC and CALLS.
run() {
  : >"$WORK/calls"
  RC=0
  OUT="$(env -i HOME="$WORK/home" PATH="$WORK/bin:$SYS" "$@" bash "$WORK/run.sh" 2>&1)" || RC=$?
  CALLS="$(cat "$WORK/calls")"
}

test_start "ghostty_on_a_mac_reads_the_same_settings"
hook run_onchange_20-ghostty-config darwin
GHOSTTY="$WORK/home/Library/Application Support/com.mitchellh.ghostty/config"
run
assert_equals "0|no" "$RC|$([[ -e "$GHOSTTY" ]] || echo no)" "nothing without settings"
mkdir -p "$WORK/home/.config/ghostty"
echo "font-size = 14" >"$WORK/home/.config/ghostty/config"
run
assert_equals "0|font-size = 14" "$RC|$(cat "$GHOSTTY")" "a copy where the app looks"
hook run_onchange_20-ghostty-config linux
mkdir -p "$WORK/home/.config/ghostty" && : >"$WORK/home/.config/ghostty/config"
run
assert_equals "0|no" "$RC|$([[ -e "$WORK/home/Library" ]] || echo no)" "and no copy on Linux"

test_start "fish_finds_its_alias_cache_ready"
hook run_onchange_after_30-regen-fish-alias-cache linux
CACHE="$WORK/home/.cache/fish/bash-aliases.fish"
mkdir -p "${CACHE%/*}"
echo old >"$CACHE"
run
assert_equals "0||old" "$RC|$OUT|$(cat "$CACHE")" "without fish nothing happens"
stub fish <<<'[ -e "$HOME/.cache/fish/bash-aliases.fish" ] || printf "a\nb\n" >"$HOME/.cache/fish/bash-aliases.fish"'
run
assert_equals "0|fish alias cache pre-warmed: 2 entries|fish -i -c exit" "$RC|$OUT|$CALLS" "fish writes a new one"
stub fish <<<'exit 1'
run
assert_equals "0|fish alias cache pre-warm produced empty file (non-fatal)" "$RC|$OUT" "a fish that fails stops no apply"

test_start "the_mirror_timer_needs_a_service_manager"
hook run_onchange_after_32-corralctl-gitea-mirror-timer linux
stub systemctl <<<'[ "$2" != show-environment ] || exit "${NO_MANAGER:-0}"'
run
assert_equals "0|systemctl --user show-environment
systemctl --user daemon-reload
systemctl --user enable --now corralctl.timer" "$RC|$CALLS" "with one, it is started"
run NO_MANAGER=1
assert_equals "0|note: no systemd user manager; corralctl.timer not enabled|systemctl --user show-environment" "$RC|$OUT|$CALLS" \
  "without, it says so and changes nothing"

test_start "zsh_completions_are_compiled_once"
hook run_onchange_after_zcompile-completions linux
FOLDER="$WORK/home/.local/share/zsh/completions"
mkdir -p "$FOLDER"
touch "$FOLDER/_dot" "$FOLDER/it's.zsh" "$FOLDER/notes.txt"
run
assert_equals "0|[zcompile] skipped (zsh not on PATH)" "$RC|$OUT" "without zsh nothing happens"
stub zsh <<<'exec sh -c "zcompile() { : >\"\$1.zwc\"; }; $2" "$3" "$4"'
run DOTFILES_SKIP_ZCOMPILE=1
assert_equals "0|[zcompile] skipped (DOTFILES_SKIP_ZCOMPILE=1)|" "$RC|$OUT|$CALLS" "nor when it is not wanted"
run
assert_equals "0|[zcompile] compiled=2 skipped=0" "$RC|$OUT" "each completion, whatever its name"
touch -d '1 hour ago' "$FOLDER/_dot" "$FOLDER/it's.zsh" 2>/dev/null || touch -A -010000 "$FOLDER/_dot" "$FOLDER/it's.zsh"
run
assert_equals "0|[zcompile] compiled=0 skipped=2" "$RC|$OUT" "and not again while it is current"
assert_equals "_dot _dot.zwc it's.zsh it's.zsh.zwc notes.txt" "$(cd "$FOLDER" && echo *)" "nor is what was compiled"

print_summary
