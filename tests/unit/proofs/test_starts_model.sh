#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034,SC2329
# proofs/Dotfiles/Starts.lean says which words of `dot ai start` and `dot ai
# run` are dot's, which are the agent's and which are the task. Here the real
# functions read them, up to the point where an agent would start; none does.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/proof-starts.XXXXXX")" && pwd -P)"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_STATE_HOME="$WORK/state" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOT_AI_RAW=1
mkdir -p "$HOME" "$XDG_CONFIG_HOME/ai/patterns"
printf 'PATTERN' >"$XDG_CONFIG_HOME/ai/patterns/p.md"

# ai.sh ends with the call of what it was asked; all of it but that.
AI="$REPO_ROOT/plugins/ai/libexec"
eval "$(sed -e '/^_ai_main "\$@"$/d' -e "s|^SCRIPT_DIR=.*|SCRIPT_DIR='$AI'|" "$AI/ai.sh")"
set +e

# Where an agent would start: what it would start with.
asked() {
  local net=yes
  [[ "$_SBX_NET_ASKED" == on ]] || net=no
  printf '%s\t%s' "${_SBX_ASKED:--}" "$net"
}
_ai_rt_agent_path() { echo /nowhere; }
_ai_rt_backend() { echo tmux; }
dot_rt_free_name() { :; }
dot_rt_name_ok() { return 0; }
_ai_rt_launch() {
  local agent="$3"
  shift 4
  printf '%s\t%s\t%s\t%s\t%s' "$AI_RT_OPT_NAME" "$AI_RT_OPT_CWD" "$(asked)" "$agent" "$(joined "$@")"
}
_ai_ensure_installed() { :; }
_ai_gateway_env() { :; }
_ai_log_run() { :; }
dot_sandbox_prepare() { :; }
_ai_invoke_provider() {
  local pattern=""
  [[ "$2" != PATTERN* ]] || pattern=p
  printf '%s\t%s\t%s\t%s' "$1" "$pattern" "$(asked)" "${2#PATTERN$'\n\n'}"
}

joined() {
  local out="" word
  for word in "$@"; do out+="|$word"; done
  printf '%s' "${out#|}"
}
# words TEXT: set WORDS to its words, a | between them.
words() {
  local rest="$1|"
  WORDS=()
  [[ -n "$1" ]] || return 0
  while [[ -n "$rest" ]]; do
    WORDS+=("${rest%%|*}")
    rest="${rest#*|}"
  done
}

start_row() {
  local bg=no out
  words "$1"
  _ai_wants_bg ${WORDS[@]+"${WORDS[@]}"} && bg=yes
  out="$(cmd_ai_start_bg ${WORDS[@]+"${WORDS[@]}"} 2>/dev/null)" || out=usage
  printf '%s\t%s\t%s\n' "$1" "$bg" "$out"
}
test_start "an_agent_in_a_terminal_of_its_own_gets_what_the_model_says"
proof_replay starts-bg start_row

once_row() {
  local out
  words "$1"
  out="$(_ai_oneshot ${WORDS[@]+"${WORDS[@]}"} 2>/dev/null)" || out=usage
  printf '%s\t%s\n' "$1" "$out"
}
test_start "a_one_shot_gets_the_prompt_the_model_says"
proof_replay starts-once once_row

print_summary
