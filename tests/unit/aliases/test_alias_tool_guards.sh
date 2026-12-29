#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# The alias files that depend on a tool or on $EDITOR: each alias exists when
# its tool does and only then, in bash and zsh, under set -eu.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

ALIASES="$REPO_ROOT/defaults/.chezmoitemplates/aliases"
SANDBOX="$(mktemp -d)"
trap 'rm -rf "${SANDBOX:?}"' EXIT
mkdir -p "$SANDBOX/empty" "$SANDBOX/Code"

# tools_dir <tool>...: print a folder that holds a stub of each tool.
tools_dir() {
  local dir tool
  dir="$(mktemp -d "$SANDBOX/tools.XXXXXX")"
  for tool in "$@"; do
    printf '#!/bin/sh\nexit 0\n' >"${dir:?}/$tool"
    chmod +x "${dir:?}/$tool"
  done
  printf '%s\n' "$dir"
}

# loaded <shell> <tools folder> <file> <names> [VAR=value...]: which of the
# names are aliases or functions after the file is sourced.
loaded() {
  local sh="$1" dir="$2" file="$3" names="$4"
  shift 4
  # shellcheck disable=SC2016
  env -i "${TRACE_ENV[@]}" HOME="$SANDBOX" PATH="$dir" "$@" "$(command -v "$sh")" -c '
    set -eu
    . "$1"
    set +eu
    for name in $(eval "echo $2"); do
      if alias "$name" >/dev/null 2>&1 || typeset -f "$name" >/dev/null 2>&1; then
        printf "%s " "$name"
      fi
    done' _ "$ALIASES/$file" "$names" 2>&1
}

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi

# file | tools | names they bring
guards="ai/ai.aliases.sh|aider claude codex fabric agy kimi gh|aid cl cod fab agyi km ghcp
ai/ai.aliases.sh|git-ai-commit git-ai-diff ollama opencode sgpt|gaic gaid ol oc aic
ai/ai.aliases.sh|autohand vibe qwen ghost ai_core|ah vb qw gt a
docker/docker.aliases.sh|docker|d dkps dki dkim dpruneaf dkvls dknls dksys dcprune dbx dstopall dports dcup dksw
docker/docker.aliases.sh|lazydocker dive hadolint|lzd ddive dlint
git/git.aliases.sh|git lazygit|git_primary_branch g ga gst gcm gd gll gb gcode gp gpb lgui grbk gsm gbs
gcloud/gcloud.aliases.sh|gcloud|gcci gcinf gccsp gcv
rust/rust.aliases.sh|cargo|cg cgb cgt cgnt
rust/rust.aliases.sh|rustup|ru rca rsh
modern/modern.aliases.sh|zoxide mise nix just rg jq yq|zz ms nx j rgi jqc yqv
modern/modern.aliases.sh|direnv gh podman fzf zellij|de ghpr p fz zj"

while IFS='|' read -r file tools names; do
  # shellcheck disable=SC2086
  present="$(tools_dir $tools)"
  for sh in "${shells[@]}"; do
    test_start "guard_${sh}_${tools// /_}"
    assert_equals "$names " "$(loaded "$sh" "$present" "$file" "$names")" "$file: with $tools"
    test_start "guard_${sh}_no_${tools// /_}"
    assert_equals "" "$(loaded "$sh" "$SANDBOX/empty" "$file" "$names")" "$file: without $tools"
  done
done <<<"$guards"

# $EDITOR picks one family; the short legacy names are opt-in.
editors="nvim nvimrc,vim
code vsc,vsclist
nano nanorc,nanoedit,ne
emacs emacsc,em
subl stt,st
other "
all="nvimrc vim vsc vsclist nanorc nanoedit ne emacsc em stt st"
while read -r editor family; do
  for sh in "${shells[@]}"; do
    test_start "editor_${sh}_${editor}"
    assert_equals "${family:+${family//,/ } }" \
      "$(loaded "$sh" "$SANDBOX/empty" editor/editor.aliases.sh "$all" \
        EDITOR="/opt/$editor" DOTFILES_LEGACY_EDITOR_ALIASES=1)" \
      "EDITOR=$editor brings its own aliases only"
  done
done <<<"$editors"

test_start "editor_legacy_names_are_opt_in"
assert_equals "nvimrc " "$(loaded bash "$SANDBOX/empty" editor/editor.aliases.sh "$all" EDITOR=nvim)" \
  "vim stays vim unless asked"

for sh in "${shells[@]}"; do
  test_start "cd_shortcuts_${sh}"
  assert_equals "cod hom usr " \
    "$(loaded "$sh" "$SANDBOX/empty" cd/cd-shortcuts.aliases.sh "app cod dsk hom mus vid usr" \
      APP_DIR=/nope CODE_DIR="$SANDBOX/Code" DESK_DIR=/nope DOCS_DIR=/nope DOTF_DIR=/nope DOWN_DIR=/nope \
      HOME_DIR="$SANDBOX" MUSIC_DIR=/nope PICS_DIR=/nope VIDS_DIR=/nope)" \
    "a shortcut exists for each directory that does"
done

# The security loader sources a tool's modules when the tool is there.
test_security_loader_sources_the_modules_it_can() {
  local module
  mkdir -p "$SANDBOX/security"
  cp "$ALIASES/security/security.aliases.sh" "$SANDBOX/security/"
  for module in openssl-certs openssl-server gpg-keys ssh-keys nmap-scanning crypto-utils security-audit ufw-rules; do
    echo "echo $module" >"$SANDBOX/security/$module.aliases.sh"
  done
  test_start "security_loads_modules_of_present_tools"
  # shellcheck disable=SC2016
  assert_equals "openssl-certs openssl-server ssh-keys crypto-utils security-audit" \
    "$(env -i "${TRACE_ENV[@]}" PATH="$(tools_dir openssl ssh)" "$(command -v bash)" -c '. "$1"' _ \
      "$SANDBOX/security/security.aliases.sh" | xargs)" \
    "each module once, in order, and none for gpg or nmap"
  assert_equals "ufw-rules crypto-utils security-audit" \
    "$(env -i "${TRACE_ENV[@]}" PATH="$(tools_dir ufw)" DOTFILES_SECURITY_MODE=strict "$(command -v bash)" -c 'OSTYPE=linux-gnu; . "$1"' _ \
      "$SANDBOX/security/security.aliases.sh" | xargs)" \
    "the firewall only in strict mode"
}
test_security_loader_sources_the_modules_it_can

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
[[ "$TESTS_FAILED" -eq 0 ]]
