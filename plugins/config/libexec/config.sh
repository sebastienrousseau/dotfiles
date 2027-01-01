#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - Config Commands (moved from core.sh, tools.sh, diagnostics.sh
# and meta.sh, P2.1). plugins/config/dot-config maps the ADR-020 spellings
# onto these; init.sh and lint.sh sit beside it.

set -euo pipefail

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[[ "$SCRIPT_DIR" == /* ]] || SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=../../../lib/dot/source-tree.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/source-tree.sh"

# _need_chezmoi: exit 127 with what to do when chezmoi is missing.
_need_chezmoi() {
  command -v chezmoi >/dev/null 2>&1 && return 0
  if dot_home_without_source; then
    ui_err "Dotfiles source" "$(dot_no_source_hint)" >&2
  else
    ui_err "chezmoi" "not installed; dot doctor fix installs it" >&2
  fi
  exit 127
}

# _need_source ARG...: in an account without dotfiles there is nothing to compare.
# A source named on the command line is chezmoi's matter.
_need_source() {
  _need_chezmoi
  [[ " $*" != *" --source"* && " $*" != *" -S"* ]] || return 0
  dot_home_without_source || return 0
  ui_err "Dotfiles source" "none in this account, so there is nothing to compare. 'dot config init <github-user>' sets it up" >&2
  exit 1
}

cmd_apply() {
  _need_chezmoi
  local src_dir
  src_dir="$(resolve_source_dir)"
  if [ -n "$src_dir" ] && [ -f "$src_dir/scripts/ops/chezmoi-apply.sh" ]; then
    exec bash "$src_dir/scripts/ops/chezmoi-apply.sh" "$@"
  fi
  exec chezmoi apply "$@"
}

## cmd_sync [--pull] [--check] [args...] — apply; --pull fetches and applies
## (chezmoi-update.sh), --check previews without applying (chezmoi-diff.sh).
## The flags are consumed here: chezmoi apply does not know the long ones, and
## takes -c for the name of a settings file (proofs/Dotfiles/Config.lean).
cmd_sync() {
  local pull=0 check=0 arg rest=()
  for arg in "$@"; do
    case "$arg" in
      --pull) pull=1 ;;
      --check | -c) check=1 ;;
      *) rest+=("$arg") ;;
    esac
  done
  [[ "$pull$check" != 11 ]] ||
    dot_usage_error "--pull fetches and applies, and --check changes nothing: use one of them"
  if [[ "$pull" -eq 1 ]]; then
    cmd_update ${rest[@]+"${rest[@]}"}
  elif [[ "$check" -eq 1 ]]; then
    cmd_diff ${rest[@]+"${rest[@]}"}
  else
    cmd_apply ${rest[@]+"${rest[@]}"}
  fi
}

cmd_update() {
  dot_check_options "dot config update" "--async --dry-run -n" "$@"
  _need_chezmoi
  local src_dir
  src_dir="$(resolve_source_dir)"
  if [ -n "$src_dir" ] && [ -f "$src_dir/scripts/ops/chezmoi-update.sh" ]; then
    exec bash "$src_dir/scripts/ops/chezmoi-update.sh" "$@"
  fi
  echo "Updating Dotfiles..."
  exec chezmoi update "$@"
}

cmd_add() {
  if [ -z "${1:-}" ]; then
    dot_usage_error "missing file: add one to the chezmoi source directory" "dot config add <file>"
  fi
  _need_chezmoi
  exec chezmoi add "$@"
}

cmd_diff() {
  _need_source "$@"
  local src_dir
  src_dir="$(resolve_source_dir)"
  if [ -n "$src_dir" ] && [ -f "$src_dir/scripts/ops/chezmoi-diff.sh" ]; then
    exec bash "$src_dir/scripts/ops/chezmoi-diff.sh" "$@"
  fi
  exec chezmoi diff "$@"
}

cmd_status() {
  _need_chezmoi
  local out rc=0
  # Capture chezmoi's stderr too so an actual tool failure surfaces
  # to the user instead of being indistinguishable from a clean tree.
  out="$(chezmoi status "$@" 2>&1)" || rc=$?
  ui_header "Dotfiles Status"
  if [[ "$rc" -ne 0 ]]; then
    _need_source "$@"
    ui_err "chezmoi" "exited $rc"
    [[ -n "$out" ]] && printf "%s\n" "$out"
    return "$rc"
  fi
  if [[ -z "$out" ]]; then
    ui_ok "Clean" "no local drift detected"
  else
    printf "%s\n" "$out"
  fi
}

cmd_remove() {
  run_script "scripts/ops/chezmoi-remove.sh" "Remove helper" "$@"
}

cmd_cd() {
  local src_dir
  src_dir="$(resolve_source_dir)"
  if [ -n "$src_dir" ]; then
    echo "$src_dir"
  else
    echo "Dotfiles source not found." >&2
    exit 1
  fi
}

# cmd_edit [file...]: the source folder in the editor, or the source of the
# named files. chezmoi opens those: it finds them and decrypts a secret one.
cmd_edit() {
  local src_dir file editor="${EDITOR:-}"
  src_dir="$(require_source_dir)"
  [ -n "$editor" ] || editor="$(command -v nvim || command -v vim)" || {
    echo "No editor found. Set \$EDITOR to open ${1:-$src_dir}."
    exit 1
  }
  # chezmoi takes an $EDITOR with options too, such as `code --wait`.
  if [ $# -eq 0 ]; then
    # shellcheck disable=SC2086 # the words of $EDITOR
    command -v "$editor" >/dev/null 2>&1 || exec $editor "$src_dir"
    exec "$editor" "$src_dir"
  fi
  _need_chezmoi
  for file in "$@"; do
    chezmoi source-path "$file" >/dev/null 2>&1 || {
      ui_err "$file" "is not managed yet; to start, run: dot config add $file" >&2
      exit 1
    }
  done
  EDITOR="$editor" exec chezmoi edit "$@"
}

cmd_commit() {
  run_script "dot_local/bin/executable_git-ai-commit" "Git AI commit script" "$@"
}

cmd_uninstall() {
  dot_check_options "dot config uninstall" "--force -f" "$@"
  run_script "scripts/uninstall.sh" "Uninstall script" "$@"
}

cmd_setup() {
  run_script "scripts/ops/setup.sh" "Setup script" "$@"
}

# _chezmoi_config: this host's chezmoi config. Its [data] overrides the
# source's .chezmoidata.toml, so the per-host profile lives there.
_chezmoi_config() {
  printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml"
}

# _host_profile: the profile in the chezmoi config's [data], or nothing.
_host_profile() {
  local cfg
  cfg="$(_chezmoi_config)"
  [[ -f "$cfg" ]] || return 0
  awk '/^[[:space:]]*\[/ { in_data = ($0 ~ /^[[:space:]]*\[[[:space:]]*data[[:space:]]*\][[:space:]]*(#.*)?$/) }
    in_data && /^[[:space:]]*profile[[:space:]]*=/ {
      sub(/^[^=]*=[[:space:]]*"/, ""); sub(/".*$/, ""); print; exit
    }' "$cfg"
}

# _set_host_profile NAME: profile = "NAME" in the chezmoi config's [data],
# replacing the key, adding it to [data], or adding [data] itself.
_set_host_profile() {
  local cfg tmp
  cfg="$(_chezmoi_config)"
  mkdir -p "$(dirname "$cfg")"
  [[ -f "$cfg" ]] || : >"$cfg"
  tmp="$(mktemp "$cfg.XXXXXX")"
  awk -v p="$1" '
    function put() { print "profile = \"" p "\""; done = 1 }
    /^[[:space:]]*\[/ {
      if (in_data && !done) put()
      in_data = ($0 ~ /^[[:space:]]*\[[[:space:]]*data[[:space:]]*\][[:space:]]*(#.*)?$/)
    }
    in_data && !done && /^[[:space:]]*profile[[:space:]]*=/ { put(); next }
    { print }
    END {
      if (in_data && !done) put()
      if (!done) { print ""; print "[data]"; put() }
    }' "$cfg" >"$tmp" && mv "$tmp" "$cfg"
}

# The profiles the setup offers (scripts/ops/setup.sh).
_PROFILES="laptop desktop server minimal"

# _profile_set NAME: set this host's profile to one the setup offers. A name
# of the user's own is kept where it is already in use.
_profile_set() {
  local new_profile="${1:-}" usage="dot config profile set <${_PROFILES// /|}>"
  if [[ -z "$new_profile" ]]; then
    dot_usage_error "missing profile name" "$usage"
  fi
  if [[ "$new_profile" == *" "* || " $_PROFILES " != *" $new_profile "* ]] &&
    [[ "$new_profile" != "$(_host_profile)" ]]; then
    dot_usage_error "'$new_profile' is not a profile" "$usage"
  fi
  _set_host_profile "$new_profile"
  ui_info "Profile" "Set to '$new_profile' in $(_chezmoi_config). Run 'dot sync' to apply."
}

# _profile_features DATA_FILE: the [features] table as `key<TAB>value`.
_profile_features() {
  local line key val
  grep -A 100 '^\[features\]' "$1" | tail -n +2 | while IFS= read -r line; do
    [[ "$line" =~ ^\[ ]] && break
    [[ -z "$line" || "$line" =~ ^# ]] && continue
    key="${line%%=*}" val="${line#*=}"
    val="${val// /}"
    printf '%s\t%s\n' "${key// /}" "${val//\"/}"
  done
}

# _profile_show DATA_FILE [--json|-j]: the active profile and the feature
# flags; with --json one config/profile.v1 object
# (schemas/cli/config-profile.v1.schema.json).
_profile_show() {
  local profile_val key val sep=""
  profile_val="$(_host_profile)"
  [[ -n "$profile_val" ]] || profile_val="$(grep '^profile' "$1" | head -1 | sed 's/.*=[[:space:]]*"\(.*\)"/\1/')"
  if [[ "$2" == --json || "$2" == -j ]]; then
    printf '{"schema":"config/profile.v1","profile":"%s","features":{' "${profile_val:-default}"
    while IFS=$'\t' read -r key val; do
      [[ "$val" == true || "$val" == false ]] || val="\"$val\""
      printf '%s"%s":%s' "$sep" "$key" "$val"
      sep=","
    done < <(_profile_features "$1")
    printf '}}\n'
    return 0
  fi
  ui_header "Dotfiles Profile"
  ui_info "Profile" "${profile_val:-default}"
  echo ""
  ui_section "Feature Flags"
  while IFS=$'\t' read -r key val; do
    ui_info "$key" "$val"
  done < <(_profile_features "$1")
}

cmd_profile() {
  local data_file
  data_file="$(resolve_chezmoi_source_dir)/.chezmoidata.toml"
  if [[ ! -f "$data_file" ]]; then
    die ".chezmoidata.toml not found"
  fi
  # A leading flag (`dot config profile --json`) is the default verb's.
  [[ "${1:-}" != -* ]] || set -- show "$@"
  case "${1:-show}" in
    show) _profile_show "$data_file" "${2:-}" ;;
    set) _profile_set "${2:-}" ;;
    *)
      dot_usage_error "unknown profile subcommand '${1:-}'" "dot config profile [show|set <name>]"
      ;;
  esac
}

cmd_bundle() {
  run_script "scripts/ops/bundle.sh" "Offline bundle script" "$@"
}

cmd_restore() {
  run_script "scripts/ops/bundle-restore.sh" "Bundle restore script" "$@"
}

cmd_sandbox() {
  local src_dir
  src_dir="$(require_source_dir)"

  if has_command docker; then
    ui_info "Launching sandbox via Docker"
    docker build -f "$src_dir/tests/Dockerfile.sandbox" -t dotfiles-sandbox "$src_dir"
    exec docker run --rm -it dotfiles-sandbox
  elif has_command podman; then
    ui_info "Launching sandbox via Podman"
    podman build -f "$src_dir/tests/Dockerfile.sandbox" -t dotfiles-sandbox "$src_dir"
    exec podman run --rm -it dotfiles-sandbox
  else
    die "Docker or Podman is required for sandbox."
  fi
}

# The subcommands, each run by cmd_<name>, and the banner section each showed
# in the module it came from (cd has none: its output is a path to capture).
_CONFIG_COMMANDS="apply sync update add diff status remove cd edit commit uninstall setup profile bundle restore sandbox"

# config_banner SUBCOMMAND ARGS...
config_banner() {
  case "${1:-}" in
    cd) ;;
    setup | profile) dot_ui_command_banner "Tools" "$1" ;;
    bundle | restore) dot_ui_command_banner "Diagnostics" "$@" ;;
    sandbox) dot_ui_command_banner "Meta" "$@" ;;
    *) dot_ui_command_banner "Core" "${1:-}" ;;
  esac
}

# config_main SUBCOMMAND ARGS... — run one subcommand, or refuse it.
config_main() {
  case "${1:-}" in
    init) exec bash "$SCRIPT_DIR/init.sh" "$@" ;;
    lint) exec bash "$SCRIPT_DIR/lint.sh" "$@" ;;
  esac
  if [[ "${1:-}" =~ ^[a-z-]+$ && " $_CONFIG_COMMANDS " == *" $1 "* ]]; then
    config_banner "$@"
    "cmd_${1//-/_}" "${@:2}"
  else
    echo "Unknown config command: ${1:-}" >&2
    exit 1
  fi
}

# Sourced (by tests), only the functions are defined.
if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  config_main "$@"
fi
