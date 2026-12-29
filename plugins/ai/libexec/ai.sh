#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Dotfiles AI Commands.
##
## Provides AI CLI status, setup, RAG query, and bridge commands.
## Wraps AI CLI tools with contextual patterns and system metadata.
## Usage: dot ai [delegate|cost|dashboard|proxy|local|status]|ai-setup|ai-query|cl|copilot|kimi|agy|ollama|opencode|aider|autohand|qwen

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/ai-roster.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ai-roster.sh"
# shellcheck source=../../../lib/dot/agent-sandbox.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/agent-sandbox.sh"
# shellcheck source-path=SCRIPTDIR source=ai/ai-commands.sh
source "$SCRIPT_DIR/ai/ai-commands.sh"
# shellcheck source-path=SCRIPTDIR source=ai/ai-provision.sh
source "$SCRIPT_DIR/ai/ai-provision.sh"
# shellcheck source-path=SCRIPTDIR source=ai/ai-probe.sh
source "$SCRIPT_DIR/ai/ai-probe.sh"
# shellcheck source-path=SCRIPTDIR source=ai/watch-service.sh
source "$SCRIPT_DIR/ai/watch-service.sh"
# shellcheck source-path=SCRIPTDIR source=ai/runtime.sh
source "$SCRIPT_DIR/ai/runtime.sh"
# shellcheck source-path=SCRIPTDIR source=ai/status.sh
source "$SCRIPT_DIR/ai/status.sh"
# shellcheck source=ai/doctor.sh
source "$SCRIPT_DIR/ai/doctor.sh"
# shellcheck source=../../../lib/dot/fleet-hosts.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/fleet-hosts.sh"
# shellcheck source-path=SCRIPTDIR source=ai/fleet.sh
source "$SCRIPT_DIR/ai/fleet.sh"

[[ -n "${DOT_AI_RAW:-}" ]] || dot_ui_command_banner "AI and Agents" "${1:-}" # raw mode: no banner

PATTERN_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ai/patterns"
AI_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/ai"
AI_STATUS_TTL="${DOTFILES_AI_STATUS_TTL:-300}"
AI_STATUS_CACHE_FILE="${AI_CACHE_DIR}/status.tsv"

# Fallback to source tree if patterns don't exist in config (common in CI).
# `.chezmoiroot` moves the source tree one level down (it holds
# `defaults` here), so probing <repo>/dot_config/… alone made this a
# no-op and `--style` died with "Pattern not found" off-deployment.
_ai_resolve_pattern_dir() {
  [[ -d "$PATTERN_DIR" ]] && return 0
  local src sub="" cand
  src="$(cd "$SCRIPT_DIR/../../.." && pwd)"
  if [[ -f "$src/.chezmoiroot" ]]; then
    sub="/$(head -1 "$src/.chezmoiroot" | tr -d '[:space:]')"
  fi
  for cand in "$src/dot_config/ai/patterns" "$src$sub/dot_config/ai/patterns"; do
    if [[ -d "$cand" ]]; then
      PATTERN_DIR="$cand"
      return 0
    fi
  done
  return 0
}
_ai_resolve_pattern_dir

_show_ai_bridge_usage() {
  echo "Usage: dot ai run \"<prompt>\"          # one-shot on Claude"
  echo "       dot ai run <tool> \"<prompt>\"   # one-shot on a tool"
  echo "       dot ai run <tool> --style <name> \"<prompt>\""
  echo "       dot ai start [tool]            # interactive session"
  echo "       dot ai start --bg <tool> [task]  # in a terminal of its own (herdr-core, else tmux)"
  echo "       dot ai start|run --sandbox <tool> ...  # writes only here, credentials hidden (docs/AI.md)"
  echo "       dot ai send <name> <text>      # give a background agent more work"
  echo "       dot ai wait [<name>]           # until it stops working (--timeout S, default 180)"
  echo "       dot ai install [tool] [--yes]  # install tools and what they need (asks first)"
  echo "       dot ai status [--json]         # each agent session of the last 24 h and its state"
  echo "       dot ai status --watch          # follow agents' states; notify when one is blocked"
  echo "       dot ai status --watch service on|off  # keep that running from login (launchd/systemd)"
  echo ""
  echo "Tools: cl codex copilot goose crush amp kimi perplexity agy ollama opencode aider autohand qwen"
  echo ""
  echo "Available styles:"
  # shellcheck disable=SC2012
  ls -1 "$PATTERN_DIR" 2>/dev/null | sed 's/\.md$//' | sed 's/^/  - /' || echo "  (none)"
}

_ai_cache_fresh() {
  local file="$1"
  [[ -f "$file" ]] || return 1
  local now mtime
  now=$(date +%s)
  mtime=$(stat -c %Y "$file" 2>/dev/null || stat -f %m "$file" 2>/dev/null || echo 0)
  ((now - mtime < AI_STATUS_TTL))
}

_ai_refresh_status_cache() {
  # Entries passed by value (not a `local -n` nameref — bash 4.3+; macOS bash is 3.2).
  local ai_entries=("$@")
  local tmp_file
  tmp_file="$(mktemp)"
  mkdir -p "$AI_CACHE_DIR"

  local total=${#ai_entries[@]}
  ui_spinner_start "Probing $total AI tools (cached for ${AI_STATUS_TTL}s)"

  local jobs="${DOTFILES_AI_PROBE_JOBS:-$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 4)}"
  local probe_dir
  probe_dir="$(mktemp -d)"

  local i=0
  local entry category role name bin desc
  local indexed=()
  for entry in "${ai_entries[@]}"; do
    IFS="|" read -r category role name bin desc <<<"$entry"
    indexed+=("$i|$bin")
    i=$((i + 1))
  done

  local _TO=""
  command -v timeout >/dev/null 2>&1 && _TO="timeout 8 "
  # shellcheck disable=SC2016
  local probe_script='
    payload="$1"; out_dir="$2"; to="$3"
    i="${payload%%|*}"; bin="${payload#*|}"
    if ! command -v "$bin" >/dev/null 2>&1; then
      printf "%s\t0\t\n" "$bin" >"$out_dir/$i"
    else
      output=$(_ai_probe_version "$bin" "$to")
      version=$(printf "%s" "$output" | sed "s/^[^0-9]*//;s/[[:space:]]*$//;s/\.$//")
      printf "%s\t1\t%s\n" "$bin" "$version" >"$out_dir/$i"
    fi
  '
  printf '%s\0' "${indexed[@]}" |
    AI_VERSION_RE="$AI_VERSION_RE" xargs -0 -I{} -P"$jobs" \
      bash -c "$(declare -f _ai_version_line _ai_probe_version)$probe_script" \
      _ {} "$probe_dir" "$_TO" \
      2>/dev/null || true

  local n
  for ((n = 0; n < i; n++)); do
    [[ -f "$probe_dir/$n" ]] && cat "$probe_dir/$n" >>"$tmp_file"
  done
  rm -rf "$probe_dir"

  ui_spinner_stop || true

  mv "$tmp_file" "$AI_STATUS_CACHE_FILE"
}

_ai_get_cached_status() {
  cat "$AI_STATUS_CACHE_FILE"
}

# _ai_mise_pkg (binary -> mise package map) is defined in plugins/ai/libexec/ai/ai-install.sh.

cmd_ai_status() {
  ui_header "AI CLI Status"

  # category|role|name|binary|description, from the roster.
  local -a ai_clis=("${AI_ROSTER_STATUS[@]}")

  if ! _ai_cache_fresh "$AI_STATUS_CACHE_FILE"; then
    _ai_refresh_status_cache "${ai_clis[@]}"
  fi

  local -a installed=() missing=()
  _ai_status_rows "${ai_clis[@]}"
  # Offer to install missing providers via mise
  _ai_offer_install

  echo ""
  if [ ${#installed[@]} -eq 0 ]; then
    ui_warn "No AI CLIs installed"
  elif [[ ! -t 0 || ! -t 1 || "${DOTFILES_NONINTERACTIVE:-0}" == "1" || "${DOTFILES_NO_TUI:-0}" == "1" ]]; then
    return 0
  elif has_command gum; then
    _ai_launch_menu
  else
    ui_info "Tip" "Install gum for interactive launcher: mise use -g gum"
  fi
}

# cmd_ai_setup / cmd_ai_query / cmd_ai_install live in plugins/ai/libexec/ai/ai-commands.sh.

_ai_log_run() {
  local provider="$1" exit_code="$2" duration_secs="$3" prompt_words="$4"
  local project ts log_bin
  project="$(basename "$PWD")"
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  log_bin="${HOME}/.local/bin/dot-ai-log"
  [[ -x "$log_bin" ]] || return 0
  "$log_bin" "$provider" "$project" "$exit_code" "$duration_secs" "$prompt_words" "$ts" || true
}

# _ai_bridge_args <args...>: parse into the caller's pattern_name / prompt:
# the words that are no option, with a blank between them.
_ai_bridge_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --help | -h)
        _show_ai_bridge_usage
        exit 0
        ;;
      --style | --pattern | -p)
        [[ $# -ge 2 && "$2" != -* ]] || {
          ui_err "Usage" "$1 needs the name of a pattern" >&2
          exit 64
        }
        pattern_name="$2"
        shift 2
        ;;
      --sandbox | --no-sandbox | --no-network)
        dot_sandbox_flag "$1"
        shift
        ;;
      *)
        [[ -z "$1" ]] || prompt="${prompt:+$prompt }$1"
        shift
        ;;
    esac
  done
}

# _ai_bridge_prompt: build the caller's full_prompt from pattern_name and
# prompt. Raw mode (DOT_AI_RAW) skips the system-metadata banner so callers
# like the cockpit get clean, streamable output.
_ai_bridge_prompt() {
  local system_context="" pattern_file metadata
  if [[ -n "$pattern_name" ]]; then
    pattern_file="$PATTERN_DIR/${pattern_name}.md"
    if [[ ! -f "$pattern_file" ]]; then
      ui_err "Pattern not found" "$pattern_name"
      exit 1
    fi
    system_context=$(cat "$pattern_file")
  fi
  if [[ -n "${DOT_AI_RAW:-}" ]]; then
    full_prompt="${system_context:+${system_context}

}${prompt}"
    return 0
  fi
  metadata="## System Metadata
- OS: $(uname -s) $(uname -r)
- Arch: $(uname -m)
- Date: $(date -u)"
  full_prompt="${system_context}

${metadata}

## User Request
${prompt}"
}

# _ai_tool_bin <tool>: the executable behind a tool name or alias, from the
# roster (cl is claude); a name it does not know is
# its own executable.
_ai_tool_bin() {
  ai_roster_bin "$1" 2>/dev/null || echo "$1"
}

# _ai_ensure_installed <tool> <bin>: return when the tool is installed or was
# just installed with consent; otherwise say how to get it and exit 1.
_ai_ensure_installed() {
  local tool="$1" tool_bin="$2" rc=0
  has_command "$tool_bin" && return 0
  ui_warn "$tool" "not installed"
  if ! ai_install_method "$tool_bin" >/dev/null; then
    ui_err "$tool" "no installer available for $tool_bin"
    exit 1
  fi
  if ! dot_consent "Install $tool now?"; then
    ui_info "Install" "dot ai install $tool_bin"
    [[ "$tool_bin" != kimi ]] || ui_info "PATH" "Kimi Code installs to ~/.kimi-code/bin; restart your shell after install"
    exit 1
  fi
  ai_prepare "$tool_bin" || exit 1
  ai_install_tool "$tool_bin" "$tool" || rc=$?
  ai_install_report "$tool_bin" "$tool" "$rc"
  [[ "$rc" == 0 ]] || exit 1
  rm -f "${AI_STATUS_CACHE_FILE:-}"
  # A native installer may write outside this shell's PATH.
  PATH="$HOME/.local/bin:$HOME/.kimi-code/bin:$PATH"
}

# Route non-Claude tools through the local gateway when one is running.
# The primary Claude ALWAYS uses its native session — never route it,
# and never set ANTHROPIC_API_KEY where Claude Code can see it (that
# disables claude.ai connectors). Routing is scoped to this run's
# subprocess; the interactive shell is never touched.
_ai_gateway_env() {
  local _ai_local_env="${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/ai-local.env"
  case "$1" in
    cl | claude) : ;;
    *)
      # shellcheck disable=SC1090
      [[ -r "$_ai_local_env" ]] && source "$_ai_local_env"
      ;;
  esac
  return 0
}

run_ai_with_context() {
  local tool="$1" pattern_name="" prompt="" full_prompt tool_bin
  shift
  _ai_bridge_args "$@"
  if [[ -z "$prompt" ]]; then
    _show_ai_bridge_usage >&2
    exit 64
  fi
  _ai_bridge_prompt
  # Resolve the binary name for the tool; install it via mise if missing.
  tool_bin="$(_ai_tool_bin "$tool")"
  _ai_ensure_installed "$tool" "$tool_bin"
  dot_sandbox_prepare "$tool_bin" || exit
  [[ -n "${DOT_AI_RAW:-}" ]] || ui_info "Executing $tool with pattern: ${pattern_name:-none}"
  _ai_gateway_env "$tool"

  # Wrap the provider invocation so we can log it to the unified AI run
  # log. Each entry feeds `dot ai cost` so users see spend across every
  # provider, not just vibe. Token-level fields are zero for providers
  # that don't surface them — the report tolerates missing data.
  local _ai_start_ts _ai_exit _ai_end_ts _ai_dur _ai_prompt_words
  _ai_start_ts=$(date +%s)
  _ai_prompt_words=$(printf '%s' "$prompt" | wc -w | tr -d ' ')
  _ai_exit=0
  _ai_invoke_provider "$tool" "$full_prompt" || _ai_exit=$?
  _ai_end_ts=$(date +%s)
  _ai_dur=$((_ai_end_ts - _ai_start_ts))
  _ai_log_run "$tool_bin" "$_ai_exit" "$_ai_dur" "$_ai_prompt_words" 2>/dev/null || true
  return "$_ai_exit"
}

_ai_usage() {
  cat <<'EOF'
Usage: ai.sh <command> [args...]

Commands:
  ai, ai-setup, ai-query, cl, and every agent in the roster:
EOF
  local names="${AI_ROSTER_NAMES[*]}"
  printf '%s\n' "${names// /, }" | fold -s -w 76 | sed 's/^/  /;s/ *$//'
}

# `dot ai <verb> …` → the function that takes the remaining arguments.
_AI_VERBS="chat:cmd_ai_chat install:cmd_ai_install update:cmd_ai_update serve:_ai_serve cost:cmd_ai_cost
login:cmd_ai_setup doctor:cmd_ai_doctor ask:cmd_ai_query run:_ai_oneshot delegate:cmd_ai_delegate
corral:cmd_ai_corral corralctl:cmd_ai_corral mcp:cmd_ai_mcp passmcp:cmd_ai_mcp draft:cmd_ai_draft eco:cmd_ai_eco top:cmd_ai_eco
status:cmd_ai_agent_status watch:cmd_ai_watch send:cmd_ai_send wait:cmd_ai_wait"

# _ai_suggest_verb <word>: print the closest public `dot ai` verb when <word>
# is a known synonym or within edit distance 2 of a verb; return 1 otherwise.
_ai_suggest_verb() {
  local w="$1"
  case "$w" in
    upgrade | upg)
      printf 'update\n'
      return 0
      ;;
    ls)
      printf 'list\n'
      return 0
      ;;
  esac
  awk -v w="$w" '
    BEGIN {
      n = split("chat install update serve cost login doctor ask run delegate corral corralctl mcp passmcp draft eco top status watch send wait list start check pattern gateway inventory policy", vs, " ")
      best = ""; best_d = 99; la = length(w)
      for (k = 1; k <= n; k++) {
        b = vs[k]; lb = length(b)
        for (i = 0; i <= la; i++) d[i, 0] = i
        for (j = 0; j <= lb; j++) d[0, j] = j
        for (i = 1; i <= la; i++) {
          for (j = 1; j <= lb; j++) {
            cost = (substr(w, i, 1) == substr(b, j, 1)) ? 0 : 1
            m = d[i - 1, j] + 1
            if (d[i, j - 1] + 1 < m) m = d[i, j - 1] + 1 # mutation: ignore + 0 gives the same m
            if (d[i - 1, j - 1] + cost < m) m = d[i - 1, j - 1] + cost
            d[i, j] = m
          }
        }
        if (d[la, lb] < best_d) { best_d = d[la, lb]; best = b }
      }
      max_d = (la <= 4) ? 1 : 2
      if (best_d <= max_d) { print best; exit 0 }
      exit 1
    }
  '
}

# _ai_refuse_near_verb [args...]: refuse a single unknown word that looks like
# a `dot ai` verb (exit 2 with a suggestion) instead of spending a model call.
_ai_refuse_near_verb() {
  [[ $# -eq 1 && "$1" =~ ^[a-z][a-z0-9_-]*$ ]] || return 1
  ! ai_roster_bin "$1" >/dev/null 2>&1 || return 1
  local suggestion
  suggestion="$(_ai_suggest_verb "$1")" || return 1
  printf "dot ai: unknown verb '%s'; did you mean 'dot ai %s'?\n" "$1" "$suggestion" >&2
  return 0
}

# Old `dot ai` words (dot has named the new spelling: the aliases of
# dot-plugin.toml) and the bare / unknown forms. `local` keeps its verb in
# "$@", as it always has.
_ai_other_verb() {
  case "${1:-}" in
    # Bare `dot ai` → the Bubble Tea cockpit (or the launcher fallback).
    "" | dashboard | dash) _ai_cockpit cmd_ai_status ;;
    tools)
      shift
      if [[ "${1:-}" == install ]]; then
        shift
        cmd_ai_install "$@"
      else
        cmd_ai_status "$@"
      fi
      ;;
    proxy | local)
      [[ "$1" == proxy ]] && shift
      has_command dot-ai-proxy && exec dot-ai-proxy "$@"
      ui_err "dot-ai-proxy" "not installed: 'dot apply' puts it in ~/.local/bin" >&2
      exit 1
      ;;
    # Bare prompt (`dot ai "fix this"`) or `dot ai <tool> "…"` → one-shot.
    # A single word close to a known verb refuses instead of spending a call.
    *)
      if _ai_refuse_near_verb "$@"; then
        return 2
      fi
      _ai_oneshot "$@"
      ;;
  esac
}

_ai_verb() {
  local entry
  for entry in $_AI_VERBS; do
    if [[ "${entry%%:*}" == "${1:-}" ]]; then
      shift
      "${entry#*:}" "$@"
      return
    fi
  done
  _ai_other_verb "$@"
}

# Dispatch — flat, verb-first surface (see docs/AI.md).
_ai_main() {
  case "${1:-}" in
    --help | -h | help) _ai_usage ;;
    "")
      _ai_usage
      exit 1
      ;;
    ai)
      shift
      _ai_verb "$@"
      ;;
    # Deprecated top-level forms — kept for muscle memory.
    ai-setup)
      _ai_deprecated "dot ai login"
      shift
      cmd_ai_setup "$@"
      ;;
    ai-query)
      _ai_deprecated "dot ai ask"
      shift
      cmd_ai_query "$@"
      ;;
    *)
      if ai_roster_bin "$1" >/dev/null; then
        _ai_deprecated "dot ai $1"
        local tool="$1"
        shift
        run_ai_with_context "$tool" "$@"
      else
        echo "Unknown ai command: ${1:-}" >&2
        exit 1
      fi
      ;;
  esac
}

_ai_main "$@"
