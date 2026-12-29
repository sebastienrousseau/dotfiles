#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/agent/libexec/agent.sh; inherits set -euo pipefail.
# The sandbox (lib/dot/agent-sandbox.sh) in dot agent: the default kept with
# the mode, the commands dot agent starts, and dot agent policy show.

_AGENT_SDK="${BASH_SOURCE[0]%/*}/../../../lib/dot"
# shellcheck source=../../../lib/dot/agent-sandbox.sh
source "${DOT_SDK:-$_AGENT_SDK}/agent-sandbox.sh"
# shellcheck source=../../../lib/dot/ai-roster.sh
source "${DOT_SDK:-$_AGENT_SDK}/ai-roster.sh"

# _agent_sandbox_choice [--sandbox|--no-sandbox]: the default dot agent mode
# set keeps: on or off as asked, else what the state file has, if anything.
# Refuses to turn on a sandbox that does not work here.
_agent_sandbox_choice() {
  local file dir rc=0
  case "${1:-}" in
    --sandbox)
      dir="$(mktemp -d "${TMPDIR:-/tmp}/dot-sandbox-try.XXXXXX")"
      dot_sandbox_flag --sandbox
      dot_sandbox_prepare true "$dir" || rc=1
      rmdir "$dir"
      [[ "$rc" == 0 ]] || return 1
      echo on
      ;;
    --no-sandbox) echo off ;;
    "")
      file="$(_agent_state_file)"
      [[ ! -f "$file" ]] || sed -n 's/^DOT_AGENT_SANDBOX=//p' "$file" | tail -n 1
      ;;
    *) dot_usage_error "unknown option: $1" "dot agent mode set <profile> [--sandbox|--no-sandbox]" ;;
  esac
}

# _agent_ready PROFILE COMMAND: refuse a PROFILE that is not there, or that the
# role may not use; else export its settings, and set DOT_SANDBOX for COMMAND
# and DOT_AGENT_SANDBOX_USED, which its checkpoint records. Whatever starts a
# command under a profile comes through here: run, delegate and replay.
# shellcheck disable=SC2034 # dot_agent_checkpoint_create (log.sh) reads it
_agent_ready() {
  _agent_profile_exists "$1" || die "Unknown agent profile: $1"
  _agent_enforce_rbac "$1"
  _agent_apply_profile_env "$1" || return
  dot_sandbox_prepare "$2" || return
  DOT_AGENT_SANDBOX_USED=off
  [[ ${#DOT_SANDBOX[@]} -eq 0 ]] || DOT_AGENT_SANDBOX_USED=on
  [[ " ${DOT_SANDBOX[*]:-} " != *" --no-network "* ]] || DOT_AGENT_SANDBOX_USED=no-network
}

# _agent_sandbox_replay CHECKPOINT: replay a command that ran in the sandbox
# in the sandbox, whatever the default is now.
_agent_sandbox_replay() {
  case "$(jq -r '.env.sandbox // ""' "$1")" in
    on) dot_sandbox_flag --sandbox ;;
    no-network) dot_sandbox_flag --no-network ;;
  esac
}

# dot agent policy show [agent] [--no-network]: what the sandbox lets an
# agent started here do, and whether it works on this machine.
_agent_policy_show() {
  local agent="" arg
  local -a net=()
  for arg in "$@"; do
    case "$arg" in
      --no-network) net=(--no-network) ;;
      *)
        agent="$(ai_roster_bin "$arg")" ||
          dot_usage_error "not an agent: $arg" "dot agent policy show [agent] [--no-network]"
        ;;
    esac
  done
  bash "${DOT_SDK:-$_AGENT_SDK}/agent-sandbox.sh" --agent "$agent" ${net[@]+"${net[@]}"} --show
}
