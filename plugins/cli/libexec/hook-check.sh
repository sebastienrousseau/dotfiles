#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# dot cli hook check [--agent <id>] — the policy hook (plan P1.1, ADR-025).
#
# Claude Code and Codex run it as a PreToolUse hook and Gemini CLI as a
# BeforeTool hook, with the tool call as JSON on stdin; and on each prompt
# (UserPromptSubmit, Gemini CLI: BeforeAgent), where the policy's [budget]
# decides (P1.3). dot cli hook install wires both. With no
# ~/.config/dotfiles/ai-policy.toml ($DOT_AI_POLICY) only the deny-only
# floor applies (_check_floor), and only when dot-policy can run.
# With one, dot-policy (lib/dot/policy-program.sh finds it) decides by
# the active mode's rules. When the policy is there but dot-policy is
# missing or fails, the call is denied, or the prompt blocked: a policy
# that cannot be checked fails closed. A verdict is printed in the form the
# agent reads, with the reason; an allow prints nothing (Gemini CLI: {}).
# It always exits 0, so an agent never reads a crash as a verdict.

set -uo pipefail

# Without this file dot-policy is not found, and the call is denied.
# shellcheck source=../../../lib/dot/policy-program.sh
source "${DOT_SDK:-${BASH_SOURCE[0]%/*}/../../../lib/dot}/policy-program.sh"

# _check_deny AGENT KIND REASON: the denial as AGENT's hook protocol reads
# it, for a tool call or (KIND prompt) a prompt.
_check_deny() {
  local r="${3//\\/\\\\}"
  r="${r//\"/\\\"}"
  if [[ "$1" == gemini ]]; then
    printf '{"decision":"deny","reason":"%s"}\n' "$r"
  elif [[ "$2" == prompt ]]; then
    printf '{"decision":"block","reason":"%s"}\n' "$r"
  else
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$r"
  fi
}

# _check_absent PATH: there is certainly no file at PATH. A link that leads
# nowhere, on the way or at the end, is there, and a folder that cannot be
# searched hides what it holds: neither may read as "no policy".
_check_absent() {
  local at="$1"
  [[ "$at" == /* ]] || at="$PWD/$at"
  [[ ! -e "$at" && ! -L "$at" ]] || return 1
  while [[ -n "$at" && ! -e "$at" && ! -L "$at" ]]; do at="${at%/*}"; done
  [[ -d "${at:-/}" && -x "${at:-/}" ]]
}

# _check_floor AGENT KIND BIN PAYLOAD: with no policy file, the deny-only
# floor deployed beside dot-policy ($DOT_AI_POLICY_FLOOR) decides a tool
# call, always in its one mode "floor". A prompt, a missing floor or a
# missing dot-policy allows, as before the floor existed: a machine without
# Go must not lose every tool call. A dot-policy that is there and fails
# denies.
_check_floor() {
  local floor="${policy_floor:-}" out=""
  if [[ "$2" == tool ]] && ! _check_absent "$floor" && ! _check_absent "$3"; then
    out="$(printf '%s' "$4" | "$3" check --agent "$1" --mode floor --policy "$floor")" ||
      out="$(_check_deny "$1" "$2" "dot ai policy: $3 is there but dot-policy is missing or failed ('dot ai policy check' says what to do); every tool call is denied")"
  fi
  if [[ -n "$out" ]]; then
    printf '%s\n' "$out"
  elif [[ "$1" == gemini ]]; then
    printf '{}\n'
  fi
}

check_main() {
  local agent=claude policy bin out payload="" kind=tool what="every tool call is denied"
  [[ "${1:-}" != --agent ]] || agent="${2:-claude}"
  policy="${DOT_AI_POLICY:-${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/ai-policy.toml}"
  dot_policy_find
  bin="${policy_program:-}"
  [[ -t 0 ]] || IFS= read -r -d '' payload || :
  if [[ "$payload" =~ \"hook_event_name\"[[:space:]]*:[[:space:]]*\"(UserPromptSubmit|BeforeAgent)\" ]]; then
    kind=prompt what="every prompt is blocked"
  fi
  # dot-policy's verdict counts only when it ran to the end: a crash, or a
  # file that is not dot-policy, must not read as an allow.
  if _check_absent "$policy"; then
    _check_floor "$agent" "$kind" "$bin" "$payload"
  elif [[ -x "$bin" ]] && out="$(printf '%s' "$payload" | "$bin" check --agent "$agent" --policy "$policy")"; then
    [[ -z "$out" ]] || printf '%s\n' "$out"
  else
    _check_deny "$agent" "$kind" "dot ai policy: $policy is set but dot-policy is missing or failed ('dot ai policy check' says what to do); $what"
  fi
}

check_main "$@"
exit 0
