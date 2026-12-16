#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - Agent Mode Commands (extracted from meta.sh)
# mode list|current|show|set|run|doctor|card|log|checkpoint|conformance

set -euo pipefail

# Guard: only define functions, do not execute on source.
# These functions are sourced by meta.sh for dispatch.

_agent_repo_root() {
  # Post-Phase-4b: agent profile/card JSON ships under defaults/dot_config/.
  # Prefer the chezmoi source dir so callers can append dot_config/... directly.
  local dir
  dir="$(resolve_chezmoi_source_dir)"
  [[ -n "$dir" ]] && {
    printf '%s\n' "$dir"
    return
  }
  require_source_dir
}

## _agent_run_bounded <seconds> <command…> — run a command under a wall-clock
## limit on every platform we ship to.
##
## `timeout` is GNU coreutils. Stock macOS has neither it nor `gtimeout`
## (that one arrives with `brew install coreutils`), so the delegate arm's
## former `timeout "$t" "$@"` meant the delegated command never ran at all on
## a clean Mac — it died 127, "command not found". perl is present on both
## macOS and the CI runners and gives us fork + alarm, which is what timeout(1)
## does. tests/framework/assertions.sh solves the same problem the same way.
##
## Exit codes follow GNU timeout: 124 on expiry, 128+N when signalled,
## otherwise the command's own status.
_agent_run_bounded() {
  local seconds="$1"
  shift
  local bin
  bin="$(type -P timeout || true)"
  [[ -n "$bin" ]] || bin="$(type -P gtimeout || true)"
  if [[ -n "$bin" ]]; then
    "$bin" "$seconds" "$@"
    return
  fi
  if command -v perl >/dev/null 2>&1; then
    perl -e '
      my $secs = shift @ARGV;
      my $pid  = fork();
      die "dot: fork failed: $!\n" unless defined $pid;
      if ($pid == 0) {
        exec { $ARGV[0] } @ARGV;
        exit 127;
      }
      my $timed_out = 0;
      $SIG{ALRM} = sub { $timed_out = 1; kill("TERM", $pid); kill("KILL", $pid); };
      alarm($secs);
      my $reaped;
      do { $reaped = waitpid($pid, 0); } while ($reaped == -1 && $!{EINTR});
      my $status = $?;
      alarm(0);
      exit(124) if $timed_out;
      exit($status & 127 ? 128 + ($status & 127) : $status >> 8);
    ' "$seconds" "$@"
    return
  fi
  # Neither available: running the command is still better than refusing to,
  # but the lost guarantee is said out loud rather than assumed.
  ui_warn "Delegate" "no timeout(1) or perl on PATH — running without a time limit"
  "$@"
}

_agent_profiles_file() {
  local repo_root
  repo_root="$(_agent_repo_root)"
  echo "${AGENT_PROFILE_CONFIG:-$repo_root/dot_config/dotfiles/agent-profiles.json}"
}

_agent_state_file() {
  echo "${AGENT_STATE_FILE:-$HOME/.config/dotfiles/agent-mode.env}"
}

_agent_default_profile() {
  local file
  file="$(_agent_profiles_file)"
  jq -r '.defaultProfile' "$file"
}

_agent_current_profile() {
  local state_file current
  state_file="$(_agent_state_file)"
  if [[ -f "$state_file" ]]; then
    current="$(sed -n 's/^DOT_AGENT_PROFILE=//p' "$state_file" | tail -n 1)"
    if [[ -n "$current" ]]; then
      echo "$current"
      return 0
    fi
  fi
  _agent_default_profile
}

_agent_profile_exists() {
  local name="$1"
  jq -e --arg name "$name" '.profiles[$name]' "$(_agent_profiles_file)" >/dev/null 2>&1
}

_agent_profile_field() {
  local name="$1" field="$2"
  jq -r --arg name "$name" --arg field "$field" '.profiles[$name][$field]' "$(_agent_profiles_file)"
}

_agent_assert_dependencies() {
  local file
  file="$(_agent_profiles_file)"
  if [[ ! -f "$file" ]]; then
    die "Agent profile config not found: $file"
  fi
  if ! command -v jq >/dev/null 2>&1; then
    die "jq is required for dot agent mode"
  fi
}

_agent_card_file() {
  local repo_root
  repo_root="$(_agent_repo_root)"
  echo "${AGENT_CARD_CONFIG:-$repo_root/dot_config/dotfiles/agent-card.json}"
}

_agent_checkpoint_file() {
  local checkpoint_id="$1"
  echo "$(dot_agent_checkpoint_dir)/${checkpoint_id}.json"
}

_agent_apply_profile_env() {
  local name="$1"
  export DOT_AGENT_PROFILE="$name"
  # Split declare-and-assign to avoid masking the field-getter's exit
  # code (SC2155). If the profile JSON is malformed, the assignment
  # now fails the function instead of silently exporting an empty value.
  local approval filesystem network mcp_profile max_steps tuple
  # One jq read of all five policy fields (was five separate jq processes on
  # every profile application). `|| return 1` preserves fail-on-malformed.
  tuple="$(jq -r --arg name "$name" \
    '.profiles[$name] | [.approval, .filesystem, .network, .mcpProfile, .maxSteps] | @tsv' \
    "$(_agent_profiles_file)")" || return 1
  IFS=$'\t' read -r approval filesystem network mcp_profile max_steps <<<"$tuple"
  export DOT_AGENT_APPROVAL="$approval"
  export DOT_AGENT_FILESYSTEM="$filesystem"
  export DOT_AGENT_NETWORK="$network"
  export DOT_AGENT_MCP_PROFILE="$mcp_profile"
  export DOT_AGENT_MAX_STEPS="$max_steps"
}

_agent_rbac_enforcement() {
  local file
  file="$(_agent_profiles_file)"
  jq -r '.rbac.enforcement // "advisory"' "$file"
}

_agent_current_role() {
  local state_file role
  state_file="$(_agent_state_file)"
  if [[ -f "$state_file" ]]; then
    role="$(sed -n 's/^DOT_AGENT_ROLE=//p' "$state_file" | tail -n 1)"
    if [[ -n "$role" ]]; then
      echo "$role"
      return 0
    fi
  fi
  jq -r '.rbac.defaultRole // "developer"' "$(_agent_profiles_file)"
}

_agent_role_allows_profile() {
  local role="$1" profile="$2"
  local file
  file="$(_agent_profiles_file)"
  jq -e --arg role "$role" --arg profile "$profile" '
    .rbac.roles[$role].allowedProfiles // [] | index($profile)
  ' "$file" >/dev/null 2>&1
}

_agent_enforce_rbac() {
  local target_profile="$1"
  local enforcement role
  enforcement="$(_agent_rbac_enforcement)"
  role="$(_agent_current_role)"
  if _agent_role_allows_profile "$role" "$target_profile"; then
    return 0
  fi
  if [[ "$enforcement" == "strict" ]]; then
    die "RBAC: role '$role' is not allowed to use profile '$target_profile' (enforcement: strict)"
  else
    ui_warn "RBAC" "role '$role' is not recommended for profile '$target_profile' (enforcement: advisory)"
  fi
}

# dot agent mode list
_agent_mode_list() {
  local current
  current="$(_agent_current_profile)"
  dot_agent_session_log "list" "$current" "ok"
  ui_header "Agent Modes"
  jq -r '.profiles | to_entries[] | "\(.key)\t\(.value.description)"' "$(_agent_profiles_file)" |
    while IFS=$'\t' read -r name description; do
      if [[ "$name" == "$current" ]]; then
        ui_ok "$name" "$description [current]"
      else
        ui_info "$name" "$description"
      fi
    done
}

# dot agent status
_agent_mode_current() {
  local current
  current="$(_agent_current_profile)"
  dot_agent_session_log "current" "$current" "ok"
  ui_header "Agent Mode"
  ui_ok "Profile" "$current"
  ui_ok "Approval" "$(_agent_profile_field "$current" "approval")"
  ui_ok "Filesystem" "$(_agent_profile_field "$current" "filesystem")"
  ui_ok "Network" "$(_agent_profile_field "$current" "network")"
  ui_ok "MCP" "$(_agent_profile_field "$current" "mcpProfile")"
}

# dot agent mode show
_agent_mode_show() {
  local name="${1:-}"
  [[ -n "$name" ]] || dot_usage_error "missing argument" "dot agent mode show <profile>"
  _agent_profile_exists "$name" || die "Unknown agent profile: $name"
  dot_agent_session_log "show" "$name" "ok"
  ui_header "Agent Mode"
  ui_ok "Profile" "$name"
  ui_ok "Description" "$(_agent_profile_field "$name" "description")"
  ui_ok "Approval" "$(_agent_profile_field "$name" "approval")"
  ui_ok "Filesystem" "$(_agent_profile_field "$name" "filesystem")"
  ui_ok "Network" "$(_agent_profile_field "$name" "network")"
  ui_ok "Max steps" "$(_agent_profile_field "$name" "maxSteps")"
  ui_ok "MCP" "$(_agent_profile_field "$name" "mcpProfile")"
}

# dot agent mode set
_agent_mode_set() {
  local name="${1:-}" state_file role=""
  [[ -n "$name" ]] || dot_usage_error "missing argument" "dot agent mode set <profile>"
  _agent_profile_exists "$name" || die "Unknown agent profile: $name"
  _agent_enforce_rbac "$name"
  state_file="$(_agent_state_file)"
  mkdir -p "$(dirname "$state_file")"
  # The role lives in the same file; rewriting it without the role would
  # drop the caller back to the default role on every mode switch.
  [[ -f "$state_file" ]] && role="$(sed -n 's/^DOT_AGENT_ROLE=//p' "$state_file" | tail -n 1)"
  cat >"$state_file" <<EOF
${role:+DOT_AGENT_ROLE=$role
}DOT_AGENT_PROFILE=$name
DOT_AGENT_APPROVAL=$(_agent_profile_field "$name" "approval")
DOT_AGENT_FILESYSTEM=$(_agent_profile_field "$name" "filesystem")
DOT_AGENT_NETWORK=$(_agent_profile_field "$name" "network")
DOT_AGENT_MCP_PROFILE=$(_agent_profile_field "$name" "mcpProfile")
DOT_AGENT_MAX_STEPS=$(_agent_profile_field "$name" "maxSteps")
EOF
  dot_agent_session_log "set" "$name" "ok" "state_file=$state_file"
  ui_ok "Agent mode" "$name"
  ui_info "State file" "$state_file"
}

# dot agent mode run
_agent_mode_run() {
  local name="${1:-}" current
  if [[ -n "$name" ]] && _agent_profile_exists "$name"; then
    shift || true
  else
    name="$(_agent_current_profile)"
  fi
  [[ $# -gt 0 ]] || dot_usage_error "missing argument" "dot agent mode run [profile] <command> [args...]"
  _agent_apply_profile_env "$name"
  local checkpoint_file checkpoint_id
  checkpoint_file="$(dot_agent_checkpoint_create "$name" "ready" "$@")"
  checkpoint_id="$(basename "$checkpoint_file" .json)"
  ui_info "Agent mode" "$name"
  dot_agent_session_log "run_start" "$name" "running" "argv=$*" "checkpoint_id=$checkpoint_id"
  # Run inside the `if` condition (errexit is suspended there) and
  # read `$?` in the else-branch: it holds the command's own status.
  # `if ! cmd; then exit_code=$?` reads the negation's status (0) and
  # silently reported every failure as exit 0.
  local exit_code=0
  if "$@"; then
    dot_agent_session_log "run_finish" "$name" "ok" "exit_code=$exit_code" "checkpoint_id=$checkpoint_id"
  else
    exit_code=$?
    dot_agent_session_log "run_finish" "$name" "failed" "exit_code=$exit_code" "checkpoint_id=$checkpoint_id"
  fi
  return "$exit_code"
}

# dot agent check
_agent_mode_doctor() {
  local file
  file="$(_agent_profiles_file)"
  dot_agent_session_log "doctor" "$(_agent_current_profile)" "ok"
  ui_header "Agent Mode Doctor"
  if jq empty "$file" >/dev/null 2>&1; then
    ui_ok "Profile config" "$file"
  else
    die "Invalid JSON: $file"
  fi
  jq -e '.profiles[.defaultProfile]' "$file" >/dev/null 2>&1 || die "Default profile missing"
  ui_ok "Default profile" "$(_agent_default_profile)"
}

# dot agent mode card
_agent_mode_card() {
  local card_file json_mode=0
  card_file="$(_agent_card_file)"
  [[ -f "$card_file" ]] || die "Agent card not found: $card_file"
  if [[ "${1:-}" == "--json" ]]; then
    json_mode=1
  fi
  dot_agent_session_log "card" "$(_agent_current_profile)" "ok"
  if [[ "$json_mode" -eq 1 ]] || ! command -v jq >/dev/null 2>&1; then
    exec cat "$card_file"
  fi
  ui_header "Agent Card"
  jq -r '
        "Name\t\(.name)",
        "Version\t\(.version)",
        "Protocols\t\(.protocols | join(", "))",
        "Default mode\t\(.defaultProfile)",
        "Support\t\(.platforms | join(", "))"
      ' "$card_file" | while IFS=$'\t' read -r key value; do
    ui_ok "$key" "$value"
  done
}

# dot agent mode log
_agent_mode_log() {
  dot_agent_session_log "log" "$(_agent_current_profile)" "ok"
  dot_agent_session_tail "${1:-20}"
}

# dot agent mode checkpoint save
_agent_checkpoint_save() {
  local name="${1:-}" checkpoint_file checkpoint_id
  if [[ -n "$name" ]] && _agent_profile_exists "$name"; then
    shift || true
  else
    name="$(_agent_current_profile)"
  fi
  [[ $# -gt 0 ]] || dot_usage_error "missing argument" "dot agent checkpoint save [profile] <command> [args...]"
  _agent_apply_profile_env "$name"
  checkpoint_file="$(dot_agent_checkpoint_create "$name" "saved" "$@")"
  checkpoint_id="$(basename "$checkpoint_file" .json)"
  dot_agent_session_log "checkpoint_save" "$name" "ok" "checkpoint_id=$checkpoint_id"
  ui_header "Agent Checkpoint"
  ui_ok "ID" "$checkpoint_id"
  ui_ok "Profile" "$name"
  ui_ok "Command" "$*"
  ui_ok "File" "$checkpoint_file"
}

# dot agent mode checkpoint list
_agent_checkpoint_list() {
  local count="${1:-20}"
  dot_agent_session_log "checkpoint_list" "$(_agent_current_profile)" "ok"
  # No jq fallback: cmd_mode refuses to run without jq.
  ui_header "Agent Checkpoints"
  dot_agent_checkpoint_tail "$count" | jq -r '"\(.id)\t\(.profile)\t\(.status)\t\(.created_at)\t\(.argv | join(" "))"' | while IFS=$'\t' read -r id profile status created_at argv; do
    ui_ok "$id" "$profile / $status / $created_at / $argv"
  done
}

# dot agent mode checkpoint show
_agent_checkpoint_show() {
  local checkpoint_id="${1:-}" checkpoint_file json_mode=0
  [[ -n "$checkpoint_id" ]] || dot_usage_error "missing argument" "dot agent checkpoint show <id> [--json]"
  shift || true
  [[ "${1:-}" == "--json" || "${1:-}" == "-j" ]] && json_mode=1
  checkpoint_file="$(_agent_checkpoint_file "$checkpoint_id")"
  [[ -f "$checkpoint_file" ]] || die "Checkpoint not found: $checkpoint_id"
  dot_agent_session_log "checkpoint_show" "$(_agent_current_profile)" "ok" "checkpoint_id=$checkpoint_id"
  if [[ "$json_mode" -eq 1 ]] || ! command -v jq >/dev/null 2>&1; then
    exec cat "$checkpoint_file"
  fi
  ui_header "Agent Checkpoint"
  jq -r '"ID\t\(.id)",
            "Profile\t\(.profile)",
            "Status\t\(.status)",
            "Created\t\(.created_at)",
            "Command\t\(.argv | join(" "))"' "$checkpoint_file" | while IFS=$'\t' read -r key value; do
    ui_ok "$key" "$value"
  done
}

# dot agent mode checkpoint replay
_agent_checkpoint_replay() {
  local checkpoint_id="${1:-}" checkpoint_file replay_profile
  local -a replay_argv=()
  [[ -n "$checkpoint_id" ]] || dot_usage_error "missing argument" "dot agent checkpoint replay <id>"
  checkpoint_file="$(_agent_checkpoint_file "$checkpoint_id")"
  [[ -f "$checkpoint_file" ]] || die "Checkpoint not found: $checkpoint_id"
  replay_profile="$(jq -r '.profile' "$checkpoint_file")"
  while IFS= read -r item; do
    replay_argv+=("$item")
  done < <(jq -r '.argv[]' "$checkpoint_file")
  [[ "${#replay_argv[@]}" -gt 0 ]] || die "Checkpoint has no replayable command: $checkpoint_id"
  _agent_apply_profile_env "$replay_profile"
  dot_agent_session_log "checkpoint_replay" "$replay_profile" "running" "checkpoint_id=$checkpoint_id"
  local exit_code=0
  if "${replay_argv[@]}"; then
    dot_agent_session_log "checkpoint_replay_finish" "$replay_profile" "ok" "checkpoint_id=$checkpoint_id" "exit_code=$exit_code"
  else
    exit_code=$?
    dot_agent_session_log "checkpoint_replay_finish" "$replay_profile" "failed" "checkpoint_id=$checkpoint_id" "exit_code=$exit_code"
  fi
  return "$exit_code"
}

# dot agent mode checkpoint
_agent_mode_checkpoint() {
  local action="${1:-list}"
  shift || true
  case "$action" in
    save)
      _agent_checkpoint_save "$@"
      ;;
    list)
      _agent_checkpoint_list "$@"
      ;;
    show)
      _agent_checkpoint_show "$@"
      ;;
    replay)
      _agent_checkpoint_replay "$@"
      ;;
    *)
      dot_usage_error "unknown checkpoint subcommand" "dot agent checkpoint [save|list|show|replay]"
      ;;
  esac
}

# dot agent delegate list: the configured delegates. Read-only, so it works
# while delegation is disabled.
_agent_delegate_list() {
  local file
  file="$(_agent_profiles_file)"
  ui_header "Agent Delegates"
  if [[ "$(jq -r '.delegation.enabled // false' "$file")" != true ]]; then
    ui_warn "Delegation" "disabled (delegation.enabled is false)"
  fi
  jq -r '.delegation.allowedDelegates // {} | to_entries[]
    | "\(.key)\t\(.value.profile)\t\(.value.timeout // 300)"' "$file" |
    while IFS=$'\t' read -r name profile timeout; do
      ui_info "$name" "profile $profile, timeout ${timeout}s"
    done
}

# dot agent delegate [list | run <name> <command>]: ADR-020 spells it as an
# object; the old `dot agent delegate <name> <command>` still runs.
_agent_delegate() {
  case "${1:-}" in
    "" | list) _agent_delegate_list ;;
    run) _agent_mode_delegate "${@:2}" ;;
    *) _agent_mode_delegate "$@" ;;
  esac
}

# dot agent delegate run <name> <command>
_agent_mode_delegate() {
  local delegate_name="${1:-}"
  [[ -n "$delegate_name" ]] || dot_usage_error "missing argument" "dot agent delegate run <name> <command> [args...]"
  shift || true
  [[ $# -gt 0 ]] || dot_usage_error "missing argument" "dot agent delegate run <name> <command> [args...]"
  local profiles_file current_profile
  profiles_file="$(_agent_profiles_file)"
  current_profile="$(_agent_current_profile)"
  # Check delegation is enabled
  local delegation_enabled
  delegation_enabled="$(jq -r '.delegation.enabled // false' "$profiles_file")"
  [[ "$delegation_enabled" == "true" ]] || die "Delegation is not enabled in agent-profiles.json"
  # Check current profile can delegate
  local can_delegate
  can_delegate="$(jq -r --arg p "$current_profile" '.profiles[$p].canDelegate // false' "$profiles_file")"
  [[ "$can_delegate" == "true" ]] || die "Profile '$current_profile' cannot delegate"
  # Check delegate name exists
  jq -e --arg d "$delegate_name" '.delegation.allowedDelegates[$d]' "$profiles_file" >/dev/null 2>&1 || die "Unknown delegate: $delegate_name"
  # Read delegate config
  local delegate_profile delegate_timeout delegate_max_steps
  delegate_profile="$(jq -r --arg d "$delegate_name" '.delegation.allowedDelegates[$d].profile' "$profiles_file")"
  delegate_timeout="$(jq -r --arg d "$delegate_name" '.delegation.allowedDelegates[$d].timeout // 300' "$profiles_file")"
  delegate_max_steps="$(jq -r --arg d "$delegate_name" '.delegation.allowedDelegates[$d].maxSteps // 4' "$profiles_file")"
  # A delegate runs under its own profile, so the caller's role must be
  # allowed that profile too; otherwise delegation sidesteps RBAC.
  _agent_enforce_rbac "$delegate_profile"
  # Apply delegate profile env
  _agent_apply_profile_env "$delegate_profile"
  export DOT_AGENT_MAX_STEPS="$delegate_max_steps"
  export DOT_AGENT_DELEGATE="$delegate_name"
  export DOT_AGENT_PARENT_PROFILE="$current_profile"
  dot_agent_session_log "delegate_start" "$delegate_profile" "running" "delegate=$delegate_name" "parent=$current_profile" "timeout=$delegate_timeout"
  ui_info "Delegating" "$delegate_name (profile: $delegate_profile, timeout: ${delegate_timeout}s)"
  local exit_code=0
  if _agent_run_bounded "$delegate_timeout" "$@"; then
    dot_agent_session_log "delegate_finish" "$delegate_profile" "ok" "delegate=$delegate_name" "exit_code=$exit_code"
    ui_ok "Delegate" "$delegate_name completed"
  else
    exit_code=$?
    dot_agent_session_log "delegate_finish" "$delegate_profile" "failed" "delegate=$delegate_name" "exit_code=$exit_code"
    ui_err "Delegate" "$delegate_name failed (exit $exit_code)"
  fi
  return "$exit_code"
}

# _agent_a2a_expect <card> <label> <jq test> <jq ok-value> <error>: one
# validation line; returns 1 when the test fails.
_agent_a2a_expect() {
  local card="$1" label="$2" test="$3" ok="$4" err="$5"
  if jq -e "$test" "$card" >/dev/null 2>&1; then
    ui_ok "$label" "$(jq -r "$ok" "$card")"
  else
    ui_err "$label" "$err"
    return 1
  fi
}

# _agent_a2a_validate <card>: check an A2A v0.3 card; returns 1 on any issue.
_agent_a2a_validate() {
  local card="$1" issues=0 sv
  jq empty "$card" >/dev/null 2>&1 || {
    ui_err "JSON" "invalid"
    exit 1
  }
  ui_header "A2A v0.3 Card Validation"
  sv="$(jq -r '.specVersion // empty' "$card")"
  if [[ "$sv" == "0.3" ]]; then
    ui_ok "specVersion" "$sv"
  else
    ui_err "specVersion" "expected 0.3, got $sv"
    issues=$((issues + 1))
  fi
  _agent_a2a_expect "$card" skills '.skills | type == "array" and length > 0' '"\(.skills | length) skills"' "missing or empty" || issues=$((issues + 1))
  _agent_a2a_expect "$card" authentication '.authentication' '"present"' "missing" || issues=$((issues + 1))
  _agent_a2a_expect "$card" signing '.signing.method' '.signing.method' "missing method" || issues=$((issues + 1))
  [[ "$issues" -eq 0 ]]
}

# dot agent mode a2a-card
_agent_mode_a2a_card() {
  local a2a_card_file json_mode=0 validate_mode=0 strict_mode=0
  local repo_root
  # `.well-known/` is NOT chezmoi-tracked — it lives at the
  # actual repo root, not the descended `defaults/` subdir.
  # Bypass `_agent_repo_root` (which descends) and read the
  # true root directly.
  repo_root="$(require_source_dir)"
  a2a_card_file="$repo_root/.well-known/agent-card.json"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --json | -j)
        json_mode=1
        shift
        ;;
      --validate | --strict | -s)
        validate_mode=1
        strict_mode=1
        shift
        ;;
      *) shift ;;
    esac
  done
  [[ -f "$a2a_card_file" ]] || die "A2A v0.3 card not found: $a2a_card_file"
  dot_agent_session_log "a2a-card" "$(_agent_current_profile)" "ok"
  if [[ "$json_mode" -eq 1 ]]; then
    exec cat "$a2a_card_file"
  fi
  if [[ "$validate_mode" -eq 1 ]]; then
    _agent_a2a_validate "$a2a_card_file" || [[ "$strict_mode" -ne 1 ]] || exit 1
    return 0
  fi
  ui_header "A2A v0.3 Agent Card"
  jq -r '
        "Name\t\(.name)",
        "Version\t\(.version)",
        "Spec\t\(.specVersion)",
        "Protocols\t\(.protocols | join(", "))",
        "Skills\t\(.skills | length) defined",
        "Auth\t\(.authentication.schemes | join(", "))",
        "Signing\t\(.signing.method)"
      ' "$a2a_card_file" | while IFS=$'\t' read -r key value; do
    ui_ok "$key" "$value"
  done
}

# dot agent card check
_agent_mode_conformance() {
  dot_agent_session_log "conformance" "$(_agent_current_profile)" "ok"
  run_script "scripts/diagnostics/a2a-conformance.sh" "A2A conformance script" "$@"
}

_agent_mode_dispatch_ext() {
  local sub="$1"
  shift
  case "$sub" in
    card) _agent_mode_card "$@" ;; log) _agent_mode_log "$@" ;;
    checkpoint) _agent_mode_checkpoint "$@" ;; delegate) _agent_delegate "$@" ;;
    a2a-card) _agent_mode_a2a_card "$@" ;; conformance) _agent_mode_conformance "$@" ;;
    *)
      echo "Usage: dot agent mode list|show|set|run; see 'dot help agent'" >&2
      exit 1
      ;;
  esac
}

cmd_mode() {
  _agent_assert_dependencies
  local sub="${1:-current}"
  if [[ -z "${1:-}" || "${1:-}" == --* ]]; then sub="current"; else shift || true; fi
  case "$sub" in
    list) _agent_mode_list "$@" ;; current) _agent_mode_current "$@" ;;
    show) _agent_mode_show "$@" ;; set) _agent_mode_set "$@" ;;
    run) _agent_mode_run "$@" ;; doctor) _agent_mode_doctor "$@" ;;
    *) _agent_mode_dispatch_ext "$sub" "$@" ;;
  esac
}
