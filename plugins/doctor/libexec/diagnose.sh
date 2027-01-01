#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
## Dotfiles Doctor.
##
## Diagnoses dotfiles environment health by checking dependencies, paths,
## and configuration integrity. Reports errors, warnings, and suggests
## remediation steps.
##
## # Usage
## dot doctor [--json|-j] [--ai]
##
## --json renders the same probes as one JSON document (the shape and key
## names of `dot doctor status --json`, plus `status` and `verdict`) instead of the
## text dashboard.
##
## # Exit Codes
## - 0: All checks passed (may have warnings)
## - 1: Critical errors detected
##
## # Idempotency
## Safe to run repeatedly. Read-only checks.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/ui.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ui.sh"
# shellcheck source=../../../lib/dot/platform.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/platform.sh"
# shellcheck source=../../../lib/dot/log.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/log.sh"
# shellcheck source=../../../lib/dot/sdk.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=check-cmd.sh
source "$SCRIPT_DIR/check-cmd.sh" # check_cmd
# shellcheck disable=SC2034 # check_cmd reads it
_DOT_MISE_ONCE=1
# shellcheck source=../../../lib/dot/ai-roster.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/ai-roster.sh" # AI_ROSTER_BINS
# shellcheck source=../../../lib/dot/probe.sh
# shellcheck disable=SC1091
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/probe.sh" # dot_probe
# shellcheck source=../../../lib/dot/generations.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/generations.sh" # dot_gen_pending
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh" # dot_chezmoi_tree
# shellcheck source=diagnose/toolchain.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/diagnose/toolchain.sh" # the toolchain sections
# shellcheck source=diagnose/desktop.sh
# shellcheck disable=SC1091
source "$SCRIPT_DIR/diagnose/desktop.sh" # niri + DMS checks
# shellcheck source=diagnose/jobs.sh
source "$SCRIPT_DIR/diagnose/jobs.sh" # launchd and systemd jobs
# shellcheck source-path=SCRIPTDIR source=doctor/platform.sh
source "$SCRIPT_DIR/diagnose/platform.sh"
# shellcheck source-path=SCRIPTDIR source=doctor/performance.sh
source "$SCRIPT_DIR/diagnose/performance.sh"
export DOT_COMMAND="doctor"

ui_init

# Extend PATH to include common non-standard install locations, unless they
# are already on it: prepending ~/.local/bin a second time made doctor's own
# PATH check report a duplicate that the user's shell does not have.
for _doctor_dir in "$HOME/.local/bin" "$HOME/.atuin/bin"; do
  case ":$PATH:" in
    *":$_doctor_dir:"*) ;;
    *) PATH="$_doctor_dir:$PATH" ;;
  esac
done
export PATH

Errors=0
Warnings=0
Passed=0
Checks=0
Results=()
Problems="" # each failure and warning, a line each: what --ai asks about
AI_DEBUG=0
JSON_OUTPUT=0

for arg in "$@"; do
  case "$arg" in
    --ai) AI_DEBUG=1 ;;
    --json | -j) JSON_OUTPUT=1 ;;
  esac
done

# JSON mode: the dashboard is written by dozens of direct printf/ui_* calls,
# so rather than guard each one, park the real stdout on fd 3 and send the
# text to /dev/null. Only the document at the end goes to fd 3.
if [[ $JSON_OUTPUT -eq 1 ]]; then
  exec 3>&1 1>/dev/null
fi

# --- Output helpers (delegate to shared ui.sh) ---
# _record <status> <name> <message> — collect one probe for --json. Same
# {check,status,message} rows health.sh emits; backslashes and quotes are
# escaped so the document stays valid whatever a probe puts in its message.
_record() {
  local status="$1" name="$2" message="${3:-}"
  name="${name//\\/\\\\}"
  name="${name//\"/\\\"}"
  message="${message//\\/\\\\}"
  message="${message//\"/\\\"}"
  Checks=$((Checks + 1))
  Results+=("{\"check\":\"${name}\",\"status\":\"${status}\",\"message\":\"${message}\"}")
}
_ok() {
  ui_ok "$1" "${2:-}"
  _record pass "$1" "${2:-}"
  Passed=$((Passed + 1))
}
_fail() {
  ui_fail "$1" "${2:-}"
  _record fail "$1" "${2:-}"
  Problems+="✗ $1: ${2:-}"$'\n'
  Errors=$((Errors + 1))
}
_warn() {
  ui_warn "$1" "${2:-}"
  _record warn "$1" "${2:-}"
  Problems+="⚠ $1: ${2:-}"$'\n'
  Warnings=$((Warnings + 1))
}

# _json_summary — the --json document. Keys follow `dot doctor status --json`
# (total/passed/warnings/failures/results); status and verdict carry what
# the text dashboard says on its last line.
_json_summary() {
  local status verdict i=0
  if [[ $Errors -eq 0 ]]; then
    status="healthy"
    if [[ $Warnings -eq 0 ]]; then
      verdict="All checks passed."
    else
      verdict="$Warnings warning(s)."
    fi
  else
    status="unhealthy"
    verdict="$Errors error(s), $Warnings warning(s). Run 'dot doctor fix' to repair."
  fi
  printf '{\n'
  printf '  "status": "%s",\n' "$status"
  printf '  "verdict": "%s",\n' "$verdict"
  printf '  "total": %d,\n' "$Checks"
  printf '  "passed": %d,\n' "$Passed"
  printf '  "warnings": %d,\n' "$Warnings"
  printf '  "failures": %d,\n' "$Errors"
  printf '  "results": [\n'
  local result
  for result in "${Results[@]+"${Results[@]}"}"; do
    if [[ $i -gt 0 ]]; then
      printf ',\n'
    fi
    printf '    %s' "$result"
    i=$((i + 1))
  done
  printf '\n  ]\n'
  printf '}\n'
}
_section() {
  echo ""
  ui_section "$1"
}

pretty_path() {
  local value="${1:-}" tilde='~' # bash 3.2 keeps the backslash of \~
  if [[ -n "$value" ]]; then
    printf '%s' "${value/#$HOME/$tilde}"
  fi
}

tool_source() {
  local path="${1:-}"
  if [[ "$path" == "$HOME/.local/share/mise/"* ]]; then
    echo "mise"
  elif [[ "$path" == /usr/bin/* || "$path" == /bin/* || "$path" == /usr/sbin/* || "$path" == /sbin/* ]]; then
    echo "system"
  else
    echo "custom"
  fi
}

# check_cmd() is provided by lib/dot/utils.sh — sourced above.

command_path() {
  local cmd="$1"
  if command -v "$cmd" &>/dev/null; then
    command -v "$cmd"
  else
    MISE_OFFLINE=1 mise which "$cmd" 2>/dev/null || echo "$cmd"
  fi
}

# --- Header ---
_doctor_header() {
  ui_header "Dotfiles Doctor"
}

# --- AI CLIs ---
_doctor_ai_clis() {
  _section "AI CLIs"
  for cmd in "${AI_ROSTER_BINS[@]}"; do
    if check_cmd "$cmd"; then
      _ok "$cmd" "$(pretty_path "$(command_path "$cmd")")"
    elif [[ -L "$HOME/.local/bin/$cmd" && ! -e "$HOME/.local/bin/$cmd" ]]; then
      _warn "$cmd" "its program is gone, an update or a cleaner removed it; to repair it: dot ai install $cmd"
    else
      ui_info "$cmd" "optional (not installed)"
    fi
  done
}

# --- Environment ---
_doctor_environment() {
  _section "Environment"
  if [[ -n "${XDG_CONFIG_HOME:-}" ]]; then
    _ok "XDG_CONFIG_HOME" "$(pretty_path "$XDG_CONFIG_HOME")"
  else
    _warn "XDG_CONFIG_HOME" "defaulting to ~/.config"
  fi

  # Validate XDG paths are absolute
  for var in XDG_CONFIG_HOME XDG_DATA_HOME XDG_CACHE_HOME XDG_STATE_HOME; do
    val="${!var:-}"
    if [[ -n "$val" ]] && [[ "$val" != /* ]]; then
      _warn "$var" "not absolute: $val"
    fi
  done

  if [[ -n "${PIPX_HOME:-}" ]]; then
    _ok "PIPX_HOME" "$(pretty_path "$PIPX_HOME")"
  else
    _warn "PIPX_HOME" "not set"
  fi
}

# --- State ---
_doctor_state() {
  _section "State"
  _doctor_chezmoi_state

  if [[ -f "$HOME/.zshrc" ]]; then
    _ok ".zshrc" "present"
  elif [[ -f "${ZDOTDIR:-$HOME/.config/zsh}/.zshrc" ]] && _ready_made; then
    _ok ".zshrc" "$(pretty_path "${ZDOTDIR:-$HOME/.config/zsh}/.zshrc")"
  elif _ready_made; then
    _ok ".zshrc" "none: zsh starts as the system sets it up"
  else
    _fail ".zshrc" "missing"
  fi

  if command -v dot >/dev/null 2>&1; then
    dot_path="$(command -v dot)"
    case "$dot_path" in
      "$HOME/.local/bin/dot" | \
        "${XDG_DATA_HOME:-$HOME/.local/share}/mise/installs/github-sebastienrousseau-dotfiles/"*/bin/dot | \
        "${XDG_DATA_HOME:-$HOME/.local/share}/mise/shims/dot")
        _ok "dot" "$(pretty_path "$dot_path")"
        ;;
      *)
        if _ready_made; then
          _ok "dot" "$(pretty_path "$dot_path")"
        else
          _warn "dot" "$(pretty_path "$dot_path") (expected ~/.local/bin/dot)"
        fi
        ;;
    esac
  else
    _fail "dot" "not found in PATH"
  fi
}

# --- State layout: $XDG_STATE_HOME/dot/<domain>/ (ADR-020 N12) ---
# install/migrate/migrate-state-to-domains.sh moves the old directory's
# entries on apply, and marks the move done. It leaves the AI gateway's
# state while the gateway runs, so that is the one thing apply cannot fix.
_doctor_state_layout() {
  local state="${XDG_STATE_HOME:-$HOME/.local/state}" pid
  if [[ -f "$state/dot/cli/migrations/state-domains.done" || ! -d "$state/dotfiles" ]]; then
    _ok "state layout" "per domain in $(pretty_path "$state/dot")"
    return 0
  fi
  pid="$(cat "$state/dotfiles/ai-serve/serve.pid" 2>/dev/null || true)"
  if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
    _warn "state layout" "the AI gateway still runs from $(pretty_path "$state/dotfiles"); stop it with dot-ai-proxy stop, then chezmoi apply"
  else
    _warn "state layout" "$(pretty_path "$state/dotfiles") is not moved yet; chezmoi apply moves it"
  fi
}

# --- Generations: a rollback that was interrupted ---
# Until it is finished the home is part old, part new, and no apply runs.
_doctor_rollback() {
  local target
  target="$(dot_gen_pending)"
  if [[ -n "$target" ]]; then
    _fail "rollback" "to $target was interrupted; finish it with dot doctor rollback"
  fi
}

# --- Agent hooks: dot cli hook run wired into each agent present ---
# dot cli hook status --unwired names the agents an install would
# change; without the hook an agent's state never reaches dot. --broken
# names those whose hooks call a dot that is gone: the policy check was on
# and has stopped, so that is a failure, not a warning.
_doctor_agent_hooks() {
  local a present="" unwired broken rc=0
  for a in claude gemini codex; do
    [[ ! -d "$HOME/.$a" ]] || present="$present, $a"
  done
  if [[ -z "$present" ]]; then
    _ok "agent hooks" "no agent configured"
    return 0
  fi
  unwired="$(dot_ask cli hook status --unwired 2>/dev/null)" || rc=$?
  if [[ "$rc" == 2 ]]; then
    _warn "agent hooks" "jq is needed to check them"
  elif broken="$(dot_ask cli hook status --broken 2>/dev/null)" && [[ -n "$broken" ]]; then
    _fail "agent hooks" "the AI policy check is not running for ${broken//$'\n'/, }: the hooks call a dot that is gone; run dot cli hook install"
  elif [[ -n "$unwired" ]]; then
    _warn "agent hooks" "not wired for ${unwired//$'\n'/, }; run dot cli hook install"
  elif [[ "$rc" != 0 ]]; then
    _warn "agent hooks" "not all wired; dot cli hook install says why"
  else
    _ok "agent hooks" "wired (${present#, })"
  fi
}

# --- AI pins: each pinned agent at its [ai_tools] version (plan P1.5) ---
# dot ai inventory show --json names each version off its pin; missing
# hooks are _doctor_agent_hooks' to report.
_doctor_ai_pins() {
  local out off line
  out="$(INV_PINNED_ONLY=1 dot_ask ai inventory show --json 2>/dev/null)" || out=""
  if [[ "$out" != *'"schema":"ai/inventory.v1"'* ]]; then
    ui_info "AI pins" "not checked (dot ai inventory show needs jq)"
    return 0
  fi
  off="$(jq -r '.drift[] | select(.kind == "version") | .message' <<<"$out")"
  if [[ -z "$off" ]]; then
    _ok "AI pins" "every pinned agent at its pin"
    return 0
  fi
  while IFS= read -r line; do
    _warn "AI pins" "$line"
  done <<<"$off"
}

# --- Pre-push audit bypass log (closes #871) ---
_doctor_pre_push_audit_bypass_log() {
  _section "Pre-Push Audit Bypass"

  bypass_log="${XDG_STATE_HOME:-$HOME/.local/state}/dot/security/audit-bypass.log"
  if [[ -s "$bypass_log" ]]; then
    # Count entries in the last 7 days (timestamps are ISO-8601 UTC).
    seven_days_ago=$(date -u -v-7d +%Y-%m-%dT00:00:00Z 2>/dev/null ||
      date -u -d "@$(($(date +%s) - 7 * 86400))" +%Y-%m-%dT00:00:00Z 2>/dev/null ||
      echo "1970-01-01T00:00:00Z")
    recent=$(awk -v cutoff="$seven_days_ago" '$1 >= cutoff' "$bypass_log" | wc -l | tr -d ' ')
    if ((recent > 0)); then
      _warn "audit bypass" "$recent push(es) bypassed in last 7 days — see $(pretty_path "$bypass_log")"
    else
      _ok "audit bypass" "log exists; no recent entries (last 7d)"
    fi
  else
    _ok "audit bypass" "clean — no pre-push audits bypassed"
  fi
}

# --- Atuin history-filter (closes #872) ---
_doctor_atuin_history_filter() {
  _section "Atuin History Filter"

  atuin_cfg="$HOME/.config/atuin/config.toml"
  if [[ ! -f "$atuin_cfg" ]] && _ready_made && ! check_cmd atuin; then
    _ok "atuin config" "atuin is not part of this system"
  elif [[ ! -f "$atuin_cfg" ]]; then
    _warn "atuin config" "not found at $(pretty_path "$atuin_cfg")"
  else
    if grep -Eq "^history_filter[[:space:]]*=" "$atuin_cfg"; then
      pattern_count=$(awk '
      /^history_filter[[:space:]]*=[[:space:]]*\[/ { inside = 1; next }
      inside && /^\]/                              { inside = 0 }
      inside && /^[[:space:]]*"/                   { count++ }
      END                                          { print count + 0 }
    ' "$atuin_cfg")
      if ((pattern_count >= 10)); then
        _ok "history_filter" "$pattern_count patterns (chezmoi-managed)"
      else
        _warn "history_filter" "$pattern_count patterns (expected ≥10 from secrets-patterns.toml)"
      fi
    else
      _fail "history_filter" "no history_filter block in $(pretty_path "$atuin_cfg") — secrets may leak into shell history"
    fi
  fi
}

# --- Git commit signing (was `dot keys sign-check`) ---
# _doctor_signing_key KEY FORMAT: the configured key can be used.
_doctor_signing_key() {
  local file="${1/#\~/$HOME}"
  if [[ "$2" == ssh ]]; then
    if [[ "$1" == ssh-* || "$1" == key::* || -f "$file" ]]; then
      _ok "signing key" "ssh $(pretty_path "$file")"
    else
      _fail "signing key" "ssh key file not found: $(pretty_path "$file")"
    fi
  elif [[ -d "${GNUPGHOME:-$HOME/.gnupg}" ]] && command -v gpg >/dev/null 2>&1 && gpg --list-keys "$1" >/dev/null 2>&1; then
    _ok "signing key" "gpg $1"
  else
    _warn "signing key" "gpg key not in the keyring: $1"
  fi
}

_doctor_git_signing() {
  _section "Git Signing"
  local key
  key="$(git config --global user.signingkey 2>/dev/null || true)"
  # Signing is opt-in: with no key there is nothing to check.
  if [[ -z "$key" ]]; then
    _ok "signing key" "none configured (optional)"
    return 0
  fi
  _doctor_signing_key "$key" "$(git config --global gpg.format 2>/dev/null || true)"
  if [[ "$(git config --global commit.gpgsign 2>/dev/null || true)" == true ]]; then
    _ok "commit.gpgsign" "every commit is signed"
  else
    _warn "commit.gpgsign" "off (git config --global commit.gpgsign true)"
  fi
}

# --- Update Tooling ---
_doctor_update_tooling() {
  _section "Update Tooling"

  if command -v antigravity >/dev/null 2>&1; then
    ag_path="$(command -v antigravity)"
    if [[ "$ag_path" == "$HOME/.local/bin/antigravity" ]]; then
      _ok "antigravity wrapper" "$(pretty_path "$ag_path")"
    else
      _warn "antigravity wrapper" "$(pretty_path "$ag_path") (expected ~/.local/bin/antigravity)"
    fi
  else
    _ok "antigravity" "optional (not installed)"
  fi

  if [[ -f "$HOME/.config/fish/fish_plugins" ]]; then
    if grep -qx "jorgebucaran/fisher" "$HOME/.config/fish/fish_plugins"; then
      _ok "fish_plugins" "contains jorgebucaran/fisher"
    else
      _warn "fish_plugins" "present but missing jorgebucaran/fisher"
    fi
  elif _ready_made; then
    _ok "fish_plugins" "not part of this system"
  else
    _fail "fish_plugins" "missing (~/.config/fish/fish_plugins)"
  fi
}

# --- Symlinks ---
# _doctor_link_ok <link>: true for links that are not worth reporting: live
# ones, browser singleton/backup links, and links into ~/Library/Caches.
_doctor_link_ok() {
  local link="$1" name
  name="$(basename "$link")"
  [[ -e "$link" ]] && return 0
  [[ "$link" == *"google-chrome-backup"* ]] && return 0
  case "$name" in
    SingletonLock | SingletonCookie | SingletonSocket) return 0 ;;
  esac
  # A link into ~/Library/Caches dangling is macOS working as designed, not a
  # health problem: the OS purges that directory whenever it wants the space,
  # and the owning tool recreates its cache on next use. ~/.config/swiftpm/cache
  # -> ~/Library/Caches/org.swift.swiftpm is the usual one; it was "fixed" by
  # recreating the target earlier the same day and had broken again by evening,
  # which is the tell that it is not fixable, only re-reported.
  case "$(readlink "$link" 2>/dev/null)" in
    "$HOME/Library/Caches/"*) return 0 ;;
  esac
  return 1
}

_doctor_symlinks() {
  broken_links=0
  broken_list=""
  for root in "$HOME/.config" "$HOME/.local/bin" "$HOME/.local/share" "$HOME/.ssh"; do
    [[ -d "$root" ]] || continue
    while IFS= read -r -d '' link; do
      _doctor_link_ok "$link" && continue
      broken_links=$((broken_links + 1))
      broken_list="${broken_list:+$broken_list, }$(pretty_path "$link")"
    done < <(find "$root" -maxdepth 3 -type l -print0 2>/dev/null)
  done

  if [[ $broken_links -eq 0 ]]; then
    _ok "symlinks" "none broken"
  else
    # Name them. "1 broken" with no path meant hunting for it by hand, twice.
    _warn "symlinks" "$broken_links broken: $broken_list"
  fi
}

# --- Portability ---
# One pass over every file: a pipeline for each took eight seconds on a Mac.
_doctor_portability() {
  local managed_path ghost_paths
  local -a files=(/dev/null)
  if _ready_made; then
    _ok "portability" "no dotfiles are set up in this account: nothing to scan"
    return 0
  elif ! command -v chezmoi >/dev/null 2>&1; then
    _warn "portability" "chezmoi not found (scan skipped)"
    return 0
  fi
  while IFS= read -r managed_path; do
    [[ "$managed_path" != "$HOME/.config/"* || ! -f "$managed_path" ]] || files+=("$managed_path")
  done < <(chezmoi managed --path-style=absolute 2>/dev/null || true)
  ghost_paths=$(
    grep -IhE '"/home/(linuxbrew)?[^$]|/Users/[^$]' "${files[@]}" 2>/dev/null |
      grep -v "linuxbrew" |
      grep -v "/mozilla/firefox" |
      grep -v "/google-chrome" |
      grep -v "/chromium" |
      grep -v "/chezmoi/chezmoi.toml" |
      grep -v "/bun/" |
      grep -v "/.bun/" |
      grep -v "/noctalia/" |
      grep -c -v -- "-backup/" ||
      true
  )
  if [[ "${ghost_paths:-0}" -gt 0 ]]; then
    _warn "portability" "$ghost_paths hardcoded paths in managed ~/.config files"
  else
    _ok "portability" "no hardcoded paths in managed ~/.config files"
  fi
}

# --- Summary ---
_doctor_summary() {
  dot_log info "doctor_complete" "errors=$Errors" "warnings=$Warnings"
  dot_metric "doctor_errors" "$Errors" "count"
  dot_metric "doctor_warnings" "$Warnings" "count"
  if [[ $JSON_OUTPUT -eq 1 ]]; then
    _json_summary >&3
  fi
  echo ""
  if [[ $Errors -eq 0 ]]; then
    if [[ $Warnings -eq 0 ]]; then
      ui_ok "Healthy" "All checks passed."
    else
      ui_ok "Healthy" "$Warnings warning(s)."
    fi
  else
    ui_fail "$Errors error(s)" "$Warnings warning(s). Run 'dot doctor fix' to repair."

    if [[ $AI_DEBUG -eq 1 ]]; then
      _section "AI Problem Analysis"
      ai_prompt="The dotfiles diagnostic 'dot doctor' found the following issues:
---
${Problems%$'\n'}
---
Suggest specific shell commands to fix these issues according to our architectural standards."
      dot_ask ai claude --style hardener "$ai_prompt"
    fi
    exit 1
  fi
  echo ""
}

# Sections in report order.
# _doctor_path_shadow: warn if another `dot` (e.g. Graphviz) shadows our CLI on PATH.
_doctor_path_shadow() {
  local resolved ver
  resolved="$(command -v dot 2>/dev/null || true)"
  [[ -n "$resolved" ]] || return 0
  ver="$("$resolved" --version 2>&1 | head -n 1 || true)"
  if [[ -z "$ver" || "$ver" == dot\ v[0-9]* || "$ver" == dot\ [0-9]* ]]; then
    _ok "dot PATH" "$resolved"
  else
    _warn "dot PATH shadow" "$resolved is not dotfiles' dot (got: $ver)"
  fi
}

_doctor_main() {
  _doctor_header
  _doctor_core_shells
  _doctor_modern_cli_tools
  _doctor_infrastructure
  _doctor_desktop
  _doctor_ai_clis
  _doctor_environment
  _doctor_path_shadow
  _doctor_login_bash
  _doctor_source_version
  _doctor_platform
  _doctor_os_specific_detection
  _doctor_state
  _doctor_state_layout
  _doctor_rollback
  _doctor_jobs
  _doctor_agent_hooks
  _doctor_ai_pins
  _doctor_pre_push_audit_bypass_log
  _doctor_atuin_history_filter
  _doctor_git_signing
  _doctor_update_tooling
  _doctor_symlinks
  _doctor_icloud_links
  _doctor_portability
  _doctor_performance
  _doctor_summary
}

# mise and others take Ctrl-C themselves and end as if they had failed; bash
# would then go on to the next check.
trap 'exit 130' INT
_doctor_main
