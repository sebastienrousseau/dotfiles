# shellcheck shell=bash disable=all
# preamble:skip - sourced as a Zsh startup fragment
# Copyright (c) 2015-2026 Dotfiles. All rights reserved.
#
# Prompt without waiting: starship and mise answer while you already type.
#
# `starship init zsh` runs starship twice before every prompt and `mise
# activate zsh` runs mise once: 60 to 220 ms after each command. Here both run
# in the background. The prompt appears at once, with the directory and the
# exit status, or as it last looked in this directory; starship's answer then
# replaces it. A command entered before mise has answered waits for mise, so it
# never runs with the environment of another directory.
#
# DOTFILES_PROMPT_ASYNC=0 before the shell starts keeps starship's and mise's
# own behaviour.

typeset -gA _DOT_ASYNC_FD _DOT_ASYNC_HANDLER
typeset -g _DOT_PROMPT_TEXT="" _DOT_PROMPT_RIGHT="" _DOT_PROMPT_LAST="" _DOT_PROMPT_PWD=""

# _dot_async_start <name> <handler> <command>...: run <command> in the
# background; <handler> gets its output when it is complete. A job of the same
# name that has not answered yet is dropped.
_dot_async_start() {
  local name=$1 handler=$2 fd=-1
  shift 2
  _dot_async_drop "$name"
  exec {fd}< <("$@" 2>/dev/null) || return 1
  _DOT_ASYNC_FD[$name]=$fd
  _DOT_ASYNC_HANDLER[$name]=$handler
  zle -F "$fd" _dot_async_ready
}

# _dot_async_drop <name>: forget a job; succeeds if there was one.
_dot_async_drop() {
  local fd=${_DOT_ASYNC_FD[$1]:-}
  [[ -n "$fd" ]] || return 1
  unset "_DOT_ASYNC_FD[$1]"
  zle -F "$fd" 2>/dev/null
  exec {fd}<&-
}

# _dot_async_finish <name>: wait for the job, if it still runs, and handle it.
_dot_async_finish() {
  local fd=${_DOT_ASYNC_FD[$1]:-} out=""
  [[ -n "$fd" ]] || return 0
  IFS= read -r -d '' -u "$fd" out
  _dot_async_drop "$1"
  "${_DOT_ASYNC_HANDLER[$1]}" "$out"
}

# zle calls this when a job has written, or ended.
_dot_async_ready() {
  _dot_async_finish "${(k)_DOT_ASYNC_FD[(r)$1]}"
}

# ── starship ────────────────────────────────────────────────────────────

# The left prompt, then the right one if the configuration has any.
_dot_prompt_run() {
  local -a args=(--terminal-width="$COLUMNS" --keymap="${KEYMAP:-}"
    --status="${STARSHIP_CMD_STATUS:-}" --pipestatus="${STARSHIP_PIPE_STATUS[*]:-}"
    --cmd-duration="${STARSHIP_DURATION:-}" --jobs="${STARSHIP_JOBS_COUNT:-0}")
  "$_DOT_STARSHIP" prompt "${args[@]}"
  (( _DOT_PROMPT_HAS_RIGHT )) || return 0
  print -n '\x1e'
  "$_DOT_STARSHIP" prompt --right "${args[@]}"
}

_dot_prompt_ready() {
  [[ -n "$1" ]] || return 0
  # Command substitution, which this replaces, drops trailing newlines.
  _DOT_PROMPT_TEXT=${1%%$'\x1e'*}
  _DOT_PROMPT_RIGHT=""
  [[ "$1" == *$'\x1e'* ]] && _DOT_PROMPT_RIGHT=${1#*$'\x1e'}
  # What the next prompt here starts from: one without a failure in it.
  if [[ "${STARSHIP_CMD_STATUS:-0}" == 0 ]]; then
    _DOT_PROMPT_LAST=$_DOT_PROMPT_TEXT _DOT_PROMPT_PWD=$PWD
  fi
  zle && zle reset-prompt
}

_dot_prompt_start() { _dot_async_start prompt _dot_prompt_ready _dot_prompt_run; }

# The last hook before a prompt: draw one now and ask starship for the rest.
_dot_prompt_precmd() {
  if [[ "$PWD" == "$_DOT_PROMPT_PWD" ]]; then
    _DOT_PROMPT_TEXT=$_DOT_PROMPT_LAST
  else
    _DOT_PROMPT_TEXT=$'\n%B%F{cyan}%(4~|…/|)%3~%f%b\n%(?.%F{green}.%F{red})%B➜%b%f '
  fi
  _DOT_PROMPT_RIGHT=""
  _dot_prompt_start
}

# _dot_async_prompt: take over from the code `starship init zsh` has set up.
_dot_async_prompt() {
  [[ "${DOTFILES_PROMPT_ASYNC:-1}" == 1 && "$PROMPT" == *starship*' prompt '* ]] || return 0
  local config=${STARSHIP_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml}
  typeset -g _DOT_STARSHIP=${${PROMPT#*\$\(}%% prompt *}
  _DOT_STARSHIP=${(Q)_DOT_STARSHIP}
  typeset -gi _DOT_PROMPT_HAS_RIGHT=0
  [[ -r "$config" && $'\n'"$(<"$config")" == *$'\n'right_format* ]] && _DOT_PROMPT_HAS_RIGHT=1
  # References, not the text: zsh would run a $(command) in a directory or
  # branch name that stood in PROMPT itself.
  PROMPT='${_DOT_PROMPT_TEXT}' RPROMPT='${_DOT_PROMPT_RIGHT}'
  (( ${+functions[starship_zle-keymap-select]} )) && starship_zle-keymap-select() { _dot_prompt_start; }
  _dotfiles_add_precmd _dot_prompt_precmd
  _dotfiles_add_preexec _dot_async_settle
  preexec_functions=(_dot_async_settle ${preexec_functions:#_dot_async_settle})
}

# ── mise ────────────────────────────────────────────────────────────────

_dot_mise_ready() {
  [[ -n "$1" ]] || return 0
  eval "$1"
  # The versions starship shows come from PATH: ask again.
  (( ${+_DOT_STARSHIP} )) && zle && _dot_prompt_start
}

# _dot_async_mise: run mise's hook of each prompt in the background. The one
# that runs on cd stays as it is: the rest of the line may need its result.
_dot_async_mise() {
  [[ "${DOTFILES_PROMPT_ASYNC:-1}" == 1 ]] || return 0
  (( ${+functions[_mise_hook]} && ${+functions[_mise_hook_precmd]} )) || return 0
  functions[_dot_mise_hook_now]=${functions[_mise_hook]}
  # mise's code reads `eval "$(mise hook-env ...)"`: print instead of eval.
  local body=${functions[_mise_hook]}
  [[ "$body" == *'eval "$('*')"'* ]] || return 0
  functions[_dot_mise_env]=${body/'eval "$('/'print -rn -- "$('}
  _mise_hook() {
    if [[ "$*" == '--reason precmd' && -o zle ]]; then
      _dot_async_start mise _dot_mise_ready _dot_mise_env "$@"
    else
      _dot_async_drop mise
      _dot_mise_hook_now "$@"
    fi
  }
}

# Before a command runs: mise first, and a prompt nobody will see is dropped.
_dot_async_settle() {
  _dot_async_drop prompt
  _dot_async_finish mise
}
