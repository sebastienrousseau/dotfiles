#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Sourced by plugins/ai/libexec/ai.sh — the `dot ai` subcommand bodies.
# Split out of ai.sh to keep that dispatcher under the 600-line limit.
# Requires ui_*/has_command/run_script (utils.sh) and run_ai_with_context
# (ai.sh) to be defined by the caller before these run.

# Re-source guard.
[[ "${_DOT_LIB_AI_COMMANDS_LOADED:-0}" == "1" ]] && return 0
_DOT_LIB_AI_COMMANDS_LOADED=1

_AI_COMMANDS_DIR="${BASH_SOURCE[0]%/*}"
[[ "$_AI_COMMANDS_DIR" == /* ]] || _AI_COMMANDS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=ai-provision.sh disable=SC1091
source "$_AI_COMMANDS_DIR/ai-provision.sh"
# shellcheck source=program.sh disable=SC1091
source "$_AI_COMMANDS_DIR/program.sh"
# shellcheck source=../../../../lib/dot/agent-sandbox.sh
source "${DOT_SDK:-$_AI_COMMANDS_DIR/../../../../lib/dot}/agent-sandbox.sh"

# _ai_deprecated <new-command> — one-line stderr hint; the old form still runs.
_ai_deprecated() {
  ui_warn "deprecated" "use: $1" >&2
}

# _ai_exec <command…>: run an agent, in the sandbox dot_sandbox_prepare set
# up when there is one.
_ai_exec() {
  ${DOT_SANDBOX[@]+"${DOT_SANDBOX[@]}"} "$@"
}

# The one-shot incantation of each roster tool, kept here (not in the ai.sh
# dispatcher) so adding a tool is a single edit and the dispatcher stays
# under the line budget. Both set _ai_invoke_provider's cmd (bash's dynamic
# scope), false for a tool they do not know.

# _ai_stdin_command <tool>: the tools that read the prompt on stdin.
_ai_stdin_command() {
  case "$1" in
    cl | claude) cmd=(claude --print) ;;
    codex) cmd=(codex exec -) ;;
    agy) cmd=(agy chat) ;;
    perplexity) cmd=(perplexity computer exec) ;;
    ollama) cmd=(ollama run --hidethinking "${DOTFILES_OLLAMA_MODEL:-qwen3.5:4b}") ;;
    *) return 1 ;;
  esac
}

# _ai_argument_command <tool> <prompt>: the tools that take it as an argument.
_ai_argument_command() {
  case "$1" in
    copilot) cmd=(copilot -sp "$2") ;;
    goose) cmd=(goose run -t "$2") ;;
    crush | opencode) cmd=("$1" run "$2") ;;
    amp) cmd=(amp -x "$2") ;;
    kimi) cmd=(kimi -p "$2" --quiet) ;;
    continue | cn) cmd=(cn -p "$2") ;;
    aider) cmd=(aider --no-pretty --no-check-update --no-show-release-notes --message "$2") ;;
    autohand | qwen) cmd=("$1" --prompt "$2") ;;
    *) return 1 ;;
  esac
}

# _ai_invoke_provider <tool> <full_prompt> — run a roster tool headlessly and
# return its exit code.
_ai_invoke_provider() {
  local tool="$1" full_prompt="$2" rc=0
  local -a cmd=()
  if _ai_stdin_command "$tool"; then
    printf "%s" "$full_prompt" | _ai_exec "${cmd[@]}" || rc=$?
  elif _ai_argument_command "$tool" "$full_prompt"; then
    _ai_exec "${cmd[@]}" || rc=$?
  else
    ui_err "Unsupported tool" "$tool"
    return 2
  fi
  return "$rc"
}

# _ai_cockpit [-c|-r|--json]: open the screen of threads (dot-ai), at the latest
# thread of this folder (-c) or at the list (-r), when it is built and we're
# on a TTY; otherwise the plain roster (CI, pipes, --plain, or before the
# binary is built).
_ai_cockpit() {
  if [[ "${1:-}" == --json ]]; then
    cmd_ai_agent_status --json
    return
  fi
  local program
  if [[ -t 1 && "${DOTFILES_NO_TUI:-0}" != "1" ]] && program="$(ai_program)"; then
    exec "$program" "$@"
  fi
  cmd_ai_status
}

# _ai_oneshot [tool] <prompt…> — run a one-shot. An optional leading tool
# name selects the provider; otherwise the prompt runs on Claude. This is
# the engine behind `dot ai "<prompt>"` and `dot ai <tool> "<prompt>"`.
_ai_oneshot() {
  local tool="claude"
  while dot_sandbox_flag "${1:-}"; do shift; done
  if [[ $# -gt 0 ]] && ai_roster_bin "$1" >/dev/null; then
    tool="$1"
    shift
  elif _ai_refuse_near_agent "$@"; then
    return 2
  fi
  run_ai_with_context "$tool" "$@"
}

# _ai_refuse_near_agent [word] [prompt]: true, after saying so, when the first
# word is an agent's name with a typing error: alone, or before a quoted
# prompt. It would go to another agent, as a part of the prompt.
_ai_refuse_near_agent() {
  local near
  [[ "${1:-}" =~ ^[a-z][a-z0-9_-]*$ ]] || return 1
  [[ $# -eq 1 || ($# -eq 2 && "$2" == *[[:space:]]*) ]] || return 1
  near="$(ai_nearest "$1" "${AI_ROSTER_NAMES[*]}")" || return 1
  printf "dot ai run: there is no agent '%s'; did you mean '%s'?\n" "$1" "$near" >&2
}

# cmd_ai_update: `dot ai update [--yes] [tool]` — update every installed
# roster tool (or one) by the route that installs it: a mise tool's pin moves
# to its newest gated release in the dotfiles checkout and is installed; a
# native tool reruns its verified installer. `dot system update` keeps the AI
# CLIs at their pins and lists the bumps; this is the request to move them.
# `--check` changes nothing: it prints "<package> <pin> -> <latest>" for each
# pin behind its latest release, which `dot system update` reports.
cmd_ai_update() {
  if [[ "${1:-}" == "--check" ]]; then
    if [[ $# -gt 1 ]]; then
      ui_err "dot ai update --check" "takes no other words: $2"
      return 2
    fi
    ai_pin_bumps
    return 0
  fi
  _ai_update "$@"
}

# _ai_update [--yes] [tool]: update the installed roster tools (or one), each
# by the route that installs it (ai-update.sh). A bulk update asks once. Non-zero when any failed.
_ai_update() {
  local target="" arg
  local -a todo=()
  dot_apply_yes_flag "$@"
  for arg in "$@"; do [[ "$arg" == -* ]] || target="${target:-$arg}"; done
  ai_update_todo "${target:-all}" || return 1
  [[ ${#todo[@]} -gt 0 ]] || return 0
  ai_prepare "${todo[@]}" || return 1
  if [[ "${target:-all}" == all ]] &&
    ! dot_consent "Update ${#todo[@]} AI tool(s) to their newest releases: ${todo[*]}?"; then
    ui_info "AI roster" "nothing updated — rerun with --yes, or: dot ai update <tool>"
    return 0
  fi
  _ai_update_each "${todo[@]}"
}

# _ai_update_each <bin>...: update and report each; non-zero when any failed.
_ai_update_each() {
  local b rc failed=0
  for b in "$@"; do
    rc=0
    ai_update_tool "$b" || rc=$?
    ai_update_report "$b" "$rc"
    [[ "$rc" == 0 ]] || failed=$((failed + 1))
  done
  rm -f "${AI_STATUS_CACHE_FILE:-}" 2>/dev/null || true
  [[ "$failed" == 0 ]] || {
    ui_err "AI roster" "$failed tool(s) not updated"
    return 1
  }
}

# _ai_serve [stop|status|logs|setup] — the local Claude gateway. `serve`
# does both: start also routes the non-Claude tools through it; stop also
# un-routes. Thin wrapper over the dot-ai-proxy lifecycle helper.
_ai_serve() {
  if ! has_command dot-ai-proxy; then
    ui_warn "dot-ai-proxy" "not found — run: dot apply"
    return 1
  fi
  case "${1:-start}" in
    "" | start)
      dot-ai-proxy start && dot-ai-proxy local on
      ;;
    stop)
      dot-ai-proxy local off
      dot-ai-proxy stop
      ;;
    status)
      dot-ai-proxy status
      ;;
    logs)
      shift
      dot-ai-proxy logs "$@"
      ;;
    setup)
      dot-ai-proxy setup
      ;;
    *)
      ui_err "Usage" "dot ai gateway serve [stop|status|logs|setup]"
      return 64
      ;;
  esac
}

# _ai_wants_bg WORD...: whether --bg is among the options before the tool;
# behind it, it is a word of the tool's, or of the task.
_ai_wants_bg() {
  while [[ "${1:-}" == -* ]]; do
    case "$1" in
      --bg) return 0 ;;
      --name | --role | --cwd) [[ $# -ge 2 ]] && shift 2 || return 1 ;;
      *) shift ;;
    esac
  done
  return 1
}

# _ai_chat_opts WORD...: the options before the tool: AI_RT_OPT_ROLE, the
# sandbox, and AI_RT_SHIFT, how many words they were; 1 on a bad role.
_ai_chat_opts() {
  AI_RT_OPT_ROLE="" AI_RT_SHIFT=0
  while :; do
    if [[ "${1:-}" == --role ]]; then
      _ai_rt_opt "${@:1:2}" || return 1
      shift
      AI_RT_SHIFT=$((AI_RT_SHIFT + 1))
    elif ! dot_sandbox_flag "${1:-}"; then
      return 0
    fi
    shift
    AI_RT_SHIFT=$((AI_RT_SHIFT + 1))
  done
}

# cmd_ai_chat [tool] — open an interactive session with a tool. With no
# tool, fall back to the roster launcher; with --bg, start it in a terminal
# of its own (runtime.sh). The words after the tool are the tool's.
cmd_ai_chat() {
  if _ai_wants_bg "$@"; then
    cmd_ai_start_bg "$@"
    return
  fi
  _ai_chat_opts "$@" || _ai_rt_usage "dot ai start [--role ROLE] <agent> [args...]" || return
  shift "$AI_RT_SHIFT"
  if [[ $# -eq 0 ]]; then
    cmd_ai_status
    return
  fi
  local tool="$1" bin
  shift
  bin="$(ai_roster_bin "$tool")" || bin="$tool"
  if ! has_command "$bin"; then
    ui_err "$tool" "not installed: dot ai install $tool"
    return 1
  fi
  dot_sandbox_prepare "$bin" || return
  _ai_chat_exec "$bin" "$@"
}

# _ai_chat_words BIN: set AI_CHAT_WORDS to what the tool needs before the
# words of the person to open a chat, and AI_CHAT_PROMPT to what its screen
# shows when it is ready, for one that has no hook to say so. Ollama alone
# opens a menu.
_ai_chat_words() {
  AI_CHAT_WORDS=() AI_CHAT_PROMPT=""
  [[ "${1##*/}" == ollama ]] || return 0
  AI_CHAT_WORDS=(run "${DOTFILES_OLLAMA_MODEL:-qwen3.5:4b}")
  # shellcheck disable=SC2034 # runtime.sh reads it
  AI_CHAT_PROMPT=">>> "
}

# _ai_chat_exec <bin> [args…]: become the tool's session, in the sandbox
# dot_sandbox_prepare set, if any.
_ai_chat_exec() {
  local bin="$1"
  shift
  _ai_chat_words "$bin"
  set -- ${AI_CHAT_WORDS[@]+"${AI_CHAT_WORDS[@]}"} "$@"
  # The one that came with this dot: what dot config apply put on PATH may
  # be older, and not know --via.
  local session_helper
  session_helper="$(resolve_chezmoi_source_dir)/dot_local/bin/executable_dot-agent-session"
  [[ -x "$session_helper" ]] || session_helper="$(command -v dot-agent-session 2>/dev/null)" || true
  if [[ -x "$session_helper" ]]; then
    [[ ${#DOT_SANDBOX[@]} -eq 0 ]] || set -- --via "${DOT_SANDBOX[@]}" "$bin" "$@"
    [[ ${#DOT_SANDBOX[@]} -gt 0 ]] || set -- "$bin" "$@"
    exec "$session_helper" ${AI_RT_OPT_ROLE:+--role "$AI_RT_OPT_ROLE"} "$@"
  fi
  exec ${DOT_SANDBOX[@]+"${DOT_SANDBOX[@]}"} "$bin" "$@"
}

# cmd_ai_setup [tool…] — authenticate / initialize AI CLIs (dot ai login).
cmd_ai_setup() {
  exec bash "$_AI_COMMANDS_DIR/../ai-setup.sh" "$@"
}

# cmd_ai_query <question…> — RAG query over the dotfiles repo (dot ai ask).
cmd_ai_query() {
  [[ -n "${1:-}" ]] || dot_usage_error "missing question" "dot ai ask \"<question>\""
  exec bash "$_AI_COMMANDS_DIR/../ask.sh" "$@"
}

# cmd_ai_install [all|native|<tool>] [--yes] — install missing roster tools,
# those with an installer of their own (they need no mise), or one.
# Prerequisites (mise, curl) are offered first; a bulk install asks once for
# the whole list. Non-zero when any tool failed to install.
_ai_install_batch() {
  local b rc failed=0
  for b in "$@"; do
    rc=0
    ai_install_tool "$b" "$b" || rc=$?
    ai_install_report "$b" "$b" "$rc"
    [[ "$rc" == 0 ]] || failed=$((failed + 1))
  done
  rm -f "${AI_STATUS_CACHE_FILE:-}" 2>/dev/null || true
  if [[ "$failed" != 0 ]]; then
    ui_err "AI roster" "$failed tool(s) not installed"
    return 1
  fi
  ui_ok "Done" "dot ai list shows them"
}

cmd_ai_install() {
  local target="" arg
  local -a todo=()
  dot_apply_yes_flag "$@"
  for arg in "$@"; do [[ "$arg" == -* ]] || target="${target:-$arg}"; done
  target="${target:-all}"
  _ai_install_todo "$target" || return 0
  ai_prepare "${todo[@]}" || return 1
  if [[ "$target" == all || "$target" == native ]] && ! dot_consent "Install ${#todo[@]} AI tool(s): ${todo[*]}?"; then
    ui_info "AI roster" "nothing installed — rerun with --yes, or: dot ai install <tool>"
    return 0
  fi
  _ai_install_batch "${todo[@]}"
}

# _ai_install_todo <all|native|tool>: fill the caller's todo with what is missing.
# Returns 1 (having said so) when there is nothing to install.
_ai_install_todo() {
  local b
  if [[ "$1" != all && "$1" != native ]]; then
    b="$(ai_roster_bin "$1")" || b="$1"
    has_command "$b" && {
      ui_ok "$b" "already installed"
      return 1
    }
    todo=("$b")
    return 0
  fi
  for b in "${AI_ROSTER_BINS[@]}"; do
    [[ "$1" == all ]] || ai_roster_native "$b" >/dev/null || continue
    # Not has_command: a new tool's directory is not on this PATH yet.
    _ai_tool_present "$b" || todo+=("$b")
  done
  [[ ${#todo[@]} -gt 0 ]] && return 0
  ui_ok "AI roster" "all tools already installed"
  return 1
}

# cmd_ai_cost [args…] — dot ai cost show: what agent sessions cost, read from
# their transcripts, the gateway's usage log and the run log, in the cockpit
# binary (dot-ai cost). --by agent|host|day|model|session, --session ID,
# --days N (--since N), --json (ai/cost-report.v1).
cmd_ai_cost() {
  local program
  if ! program="$(ai_program)"; then
    ui_err "dot ai cost" "needs the cockpit binary dot-ai: DOTFILES_AI=1 dot apply installs it" >&2
    return 1
  fi
  "$program" cost "$@"
}

# cmd_ai_corral [status|sync|doctor|mcp|args…] — workspace & multi-forge repo plane.
cmd_ai_corral() {
  if ! has_command corralctl; then
    ui_warn "corralctl" "not installed — run: dot ai install corralctl (or mise install github:sebastienrousseau/corralctl)"
    return 1
  fi
  case "${1:-status}" in
    status)
      shift || true
      corralctl status "${1:-$HOME/Code}"
      ;;
    doctor)
      shift
      corralctl doctor "${1:-$HOME/Code}" --refresh-tags
      ;;
    sync)
      shift
      corralctl "${1:-sebastienrousseau}" -c 8
      ;;
    mcp)
      shift
      corralctl mcp "$@"
      ;;
    *)
      corralctl "$@"
      ;;
  esac
}

# cmd_ai_mcp [check|graph|watch|attest|verify|doctor] — passmcp 9-repo governance plane.
cmd_ai_mcp() {
  local sub="${1:-doctor}"
  shift || true
  case "$sub" in
    doctor)
      dot_ask mcp doctor "$@"
      ;;
    graph)
      if has_command passmcp-graph; then
        passmcp-graph "$@"
      else
        ui_warn "passmcp-graph" "not installed — run: dot ai install passmcp-graph (or mise install github:sebastienrousseau/passmcp-graph)"
        return 1
      fi
      ;;
    check | watch | attest | verify | sbom | tui | serve | --version | version | --help | help)
      if has_command passmcp; then
        passmcp "$sub" "$@"
      else
        ui_warn "passmcp" "not installed — run: dot ai install passmcp (or mise install github:sebastienrousseau/passmcp)"
        return 1
      fi
      ;;
    *)
      ui_err "Usage" "dot ai mcp [doctor|check|graph|watch|attest|verify|sbom|tui|serve|--version]"
      return 64
      ;;
  esac
}

# cmd_ai_draft [--green] <args…> — grounded 5-phase research & C2PA synthesis via draft.
cmd_ai_draft() {
  if ! has_command draft; then
    ui_warn "draft" "not installed — run: dot ai install draft (or mise install github:sebastienrousseau/draft)"
    return 1
  fi
  if [[ $# -eq 0 ]]; then
    ui_err "Usage" "dot ai draft [--green] <topic-or-sources...>"
    return 64
  fi
  if [[ "${1:-}" == "--green" ]]; then
    shift
    if has_command ollama; then
      draft --extract-engine ollama --write-engine claude --second-gate "$@"
      return $?
    fi
  fi
  draft "$@"
}

# cmd_ai_agent_status [--json|--fleet|--watch] — dot ai status: each agent
# session heard from in the last 24 h and its state, from the files each
# agent's hook writes (dot cli hook install wires them); no watcher needed.
# With the cockpit binary, the table has each session's cost.
cmd_ai_agent_status() {
  local costs program rc=0
  if [[ " $* " == *" --watch "* ]]; then
    ai_status_watch "$@"
    return
  fi
  if [[ " $* " == *" --fleet "* ]]; then
    ai_status_fleet "$@"
    return
  fi
  if [[ " $* " == *" --json "* ]] || ! program="$(ai_program)"; then
    dot_ask cli hook status --live "$@"
    return
  fi
  costs="$(mktemp "${TMPDIR:-/tmp}/dot-ai-costs.XXXXXX")" || return 1
  "$program" cost --by session --tsv >"$costs" 2>/dev/null || :
  dot_ask cli hook status --live --costs "$costs" "$@" || rc=$?
  rm -f "$costs"
  return "$rc"
}

# cmd_ai_eco [args…]: the health of every AI tool and of the gateway.
cmd_ai_eco() {
  ui_header "AI Ecosystem & Green Compute"
  _ai_doctor_report
}
