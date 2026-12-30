#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016
# The small functions and settings of fish and zsh that no other test runs,
# each in its own shell, in an empty home, with stand-ins for what they call.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

CONFIG="$REPO_ROOT/defaults/dot_config"
WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/small-functions.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
FISH_BIN="$(command -v fish)"
ZSH_BIN="$(command -v zsh)"

# begin NAME SHELL: start a test in a new home; fails when SHELL is missing.
begin() {
  test_start "$1"
  if [[ -z "$2" ]]; then
    test_skip "its shell is not installed"
    return 1
  fi
  H="$(mktemp -d "$WORK/home.XXXXXX")"
  mkdir -p "$H/bin"
  : >"$H/calls"
}

# stub NAME: a command that records its words, then runs its stdin.
stub() {
  { printf '#!/bin/sh\necho "%s $*" >>"$HOME/calls"\n' "$1" && cat; } >"${H:?}/bin/$1"
  chmod +x "${H:?}/bin/$1"
}

# in_fish SCRIPT [VAR=value...], in_zsh SCRIPT [VAR=value...]: set OUT and RC.
in_fish() {
  RC=0
  OUT="$(cd "$H" && env -i HOME="$H" CONFIG="$CONFIG" PATH="$H/bin:/usr/bin:/bin" "${@:2}" "$FISH_BIN" --no-config -c "$1" 2>&1)" || RC=$?
}
in_zsh() {
  RC=0
  OUT="$(cd "$H" && env -i HOME="$H" CONFIG="$CONFIG" PATH="$H/bin:/usr/bin:/bin" "${@:2}" "$ZSH_BIN" -f -c "$1" 2>&1)" || RC=$?
}

if begin "fish_loads_only_the_secrets_it_was_told_to" "$FISH_BIN"; then
  stub dot <<<'echo "set -gx FROM_$3 yes"'
  LOAD='source $CONFIG/fish/conf.d/10-secrets.fish; echo "$FROM_work|$FROM_home"'
  in_fish "$LOAD" DOTFILES_SECRETS_BUCKET_NAMES=work
  assert_equals "0|||" "$RC|$OUT|$(cat "$H/calls")" "none, unless it was asked for"
  in_fish "$LOAD" DOTFILES_SECRETS_AUTO_LOAD=1 "DOTFILES_SECRETS_BUCKET_NAMES=work, home,"
  assert_equals "0|yes|yes|dot secret export work --shell fish
dot secret export home --shell fish" "$RC|$OUT|$(cat "$H/calls")" "each bucket by its name"
fi

if begin "fish_clears_only_its_own_cache" "$FISH_BIN"; then
  CLEAR='source $CONFIG/fish/functions/_cached_eval_clear.fish; _cached_eval_clear'
  in_fish "$CLEAR"
  assert_equals "0|Cleared 0 cached eval file(s) from $H/.cache/fish" "$RC|$OUT" "with no cache there is nothing to do"
  mkdir -p "$H/.cache/fish" "$H/other/fish"
  touch "$H/.cache/fish/"{a-init.fish,b-init.bin,bash-aliases.fish} "$H/other/fish/c-init.fish"
  in_fish "$CLEAR"
  assert_equals "0|Cleared 2 cached eval file(s) from $H/.cache/fish|bash-aliases.fish" "$RC|$OUT|$(ls "$H/.cache/fish")" "other files stay"
  in_fish "$CLEAR" XDG_CACHE_HOME="$H/other"
  assert_equals "0|Cleared 1 cached eval file(s) from $H/other/fish" "$RC|$OUT" "wherever the cache is"
fi

if begin "fish_starts_the_daemon_of_pueue_once" "$FISH_BIN"; then
  UP='function sleep; end; source $CONFIG/fish/functions/_pueue_up.fish; _pueue_up'
  stub pueue <<<'[ -e "$HOME/running" ]'
  stub pueued <<<': >"$HOME/running"'
  in_fish "$UP"
  in_fish "$UP"
  assert_equals "0||1" "$RC|$OUT|$(grep -c '^pueued -d$' "$H/calls")" "and not when it runs"
  rm "$H/running"
  stub pueued <<<'exit 1'
  in_fish "$UP"
  assert_equals "1|pueue: its daemon did not start; run pueued to see why" "$RC|$OUT" "it says when that fails"
fi

if begin "fish_goes_to_a_folder_and_lists_it" "$FISH_BIN"; then
  mkdir "$H/there" && touch "$H/there/file"
  for name in goto cdls cdl; do
    in_fish 'for f in goto cdls cdl; source $CONFIG/fish/functions/$f.fish; end; '"$name"' there; pwd'
    assert_equals "0|file
$H/there" "$RC|$OUT" "$name"
  done
  GOTO='source $CONFIG/fish/functions/goto.fish; goto'
  in_fish "$GOTO"
  assert_equals "1|[ERROR] No directory provided. Use 'goto --help' for usage." "$RC|$OUT" "goto needs a folder"
  in_fish "$GOTO nowhere"
  assert_equals "1|[ERROR] 'nowhere' is not a valid directory." "$RC|$OUT" "that is there"
  in_fish "$GOTO --help"
  assert_contains "Usage: goto [directory]" "$OUT" "goto has a help text"
  in_fish 'source $CONFIG/fish/functions/cdls.fish; cdls --help'
  assert_contains "Usage: cdls [directory]" "$OUT" "and so has cdls"
fi

if begin "fish_adds_a_folder_to_the_path_once" "$FISH_BIN"; then
  stub flatpak <<<'echo /var/lib/flatpak'
  CACHE='source $CONFIG/fish/conf.d/000-perf-cache.fish; set -g PATH /usr/bin /bin;'
  in_fish "$CACHE"' fish_add_path -g --move /new; fish_add_path /bin; fish_add_path --append /last /new; echo $PATH'
  assert_equals "0|/new /usr/bin /bin /last" "$RC|$OUT" "in front, or at the end"
  FLATPAK='source $CONFIG/fish/conf.d/000-perf-cache.fish; flatpak --installations; flatpak --installations; flatpak list'
  in_fish "$FLATPAK"
  assert_equals "0|/var/lib/flatpak
/var/lib/flatpak
/var/lib/flatpak|flatpak --installations
flatpak list" "$RC|$OUT|$(cat "$H/calls")" "flatpak is asked for its folders once"
fi

if begin "zsh_suggests_what_fits_the_project" "$ZSH_BIN"; then
  SUGGEST='source $CONFIG/shell/custom/context_suggest.zsh; suggest_context_commands'
  in_zsh "$SUGGEST"
  assert_equals "0|No context-specific suggestions found for this directory." "$RC|$OUT" "nothing for an empty folder"
  for pair in "package.json=npm test" "yarn.lock=yarn test" "pnpm-lock.yaml=pnpm test" "Cargo.toml=cargo check" "go.mod=go test ./..." \
    "pyproject.toml=python -m venv .venv" "main.py=python main.py" "app.py=python app.py" \
    "Dockerfile=docker build -t . ." "compose.yaml=docker compose down"; do
    touch "$H/${pair%%=*}"
    in_zsh "$SUGGEST"
    assert_contains " ${pair#*=}" "$OUT" "for ${pair%%=*}"
  done
fi

if begin "zsh_asks_about_the_command_that_failed" "$ZSH_BIN"; then
  ASK='source $CONFIG/shell/custom/error_analysis.zsh; fc() { print -r -- "$LAST"; }; analyze_last_error'
  in_zsh "$ASK"
  assert_equals "1|No history found to analyze." "$RC|$OUT" "without one there is no question"
  in_zsh "$ASK" "LAST=git nothing" DOTFILES_DIR="$H/none"
  assert_contains "Error: ai_core wrapper not found." "$OUT" "nor without the helper"
  mkdir -p "$H/.local/bin" "$H/checkout/defaults/dot_local/bin"
  printf 'echo "checkout $*"\n' >"$H/checkout/defaults/dot_local/bin/executable_ai_core"
  in_zsh "$ASK" "LAST=git nothing" DOTFILES_DIR="$H/checkout"
  assert_contains "checkout query I ran the command: 'git nothing' and it failed." "$OUT" "the one of the checkout"
  printf '#!/bin/sh\necho "installed $*"\n' >"$H/.local/bin/ai_core" && chmod +x "$H/.local/bin/ai_core"
  in_zsh "$ASK" "LAST=git nothing" DOTFILES_DIR="$H/checkout"
  assert_contains "installed query I ran the command: 'git nothing' and it failed." "$OUT" "or the installed one, first"
fi

if begin "fzf_searches_with_the_fastest_tool" "$ZSH_BIN"; then
  FZF='path=($HOME/bin); source $CONFIG/fzf/fzf.zsh; print -r -- "${FZF_DEFAULT_COMMAND%% *}|${FZF_ALT_C_COMMAND%% *}|${FZF_DEFAULT_OPTS:+set}"'
  in_zsh "$FZF"
  assert_equals "0|||" "$RC|$OUT" "nothing is set without fzf"
  stub fzf <<<''
  stub rg <<<''
  in_zsh "$FZF"
  assert_equals "0|rg||set" "$RC|$OUT" "with ripgrep"
  stub fd <<<''
  in_zsh "$FZF"
  assert_equals "0|fd|fd|set" "$RC|$OUT" "and rather with fd"
fi

print_summary
