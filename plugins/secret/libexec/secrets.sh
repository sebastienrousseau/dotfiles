#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Dotfiles CLI - Secrets/Env Commands
# secrets-init, secrets, secrets-create, ssh-key, env load

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../../../lib/dot/sdk.sh
source "${DOT_SDK:-$SCRIPT_DIR/../../../lib/dot}/sdk.sh"
# shellcheck source=secret/secrets_provider.sh
source "$SCRIPT_DIR/secret/secrets_provider.sh"

dot_ui_command_banner "Secrets" "${1:-}" "$@"

dot_data_file() {
  local src_dir
  src_dir="$(resolve_chezmoi_source_dir)"
  [[ -z "$src_dir" ]] && src_dir="$(require_source_dir)"
  printf "%s\n" "$src_dir/.chezmoidata.toml"
}

# _policy_value FILE TABLE KEY: KEY's value in FILE's [TABLE], unquoted.
_policy_value() {
  [[ -f "$1" ]] || return 0
  awk -F'=' -v table="[$2]" -v key="$3" '
    { line = $0; gsub(/[[:space:]]/, "", line) }
    line == table {in_policy=1; next}
    /^[[:space:]]*\[/ {if (in_policy) exit}
    in_policy { k = $1; gsub(/[[:space:]]/, "", k) }
    in_policy && k == key {
      gsub(/["[:space:]]/, "", $2); print $2; exit
    }
  ' "$1"
}

# _secrets_policy KEY: this host's [data.secrets.policy] in chezmoi.toml
# (written by `scripts/ops/setup.sh`), else the source's [secrets.policy].
_secrets_policy() {
  local value
  value="$(_policy_value "${XDG_CONFIG_HOME:-$HOME/.config}/chezmoi/chezmoi.toml" data.secrets.policy "$1")"
  [[ -n "$value" ]] || value="$(_policy_value "$(dot_data_file)" secrets.policy "$1")"
  printf '%s\n' "$value"
}

dot_load_secrets_policy_env() {
  local provider auto_load
  provider="$(_secrets_policy provider)"
  # Who chose the provider (dot secret status): the environment, the policy,
  # or dot itself (auto) when neither names one.
  SECRETS_PROVIDER_FROM=auto
  [[ -z "$provider" || "$provider" == auto ]] || SECRETS_PROVIDER_FROM=policy
  [[ -z "${DOTFILES_SECRETS_PROVIDER:-}" ]] || SECRETS_PROVIDER_FROM=environment
  auto_load="$(_secrets_policy auto_load)"

  if [[ -n "$provider" && -z "${DOTFILES_SECRETS_PROVIDER:-}" ]]; then
    export DOTFILES_SECRETS_PROVIDER="$provider"
  fi
  if [[ -n "$auto_load" && -z "${DOTFILES_SECRETS_AUTO_LOAD:-}" ]]; then
    if [[ "$auto_load" == "true" ]]; then
      export DOTFILES_SECRETS_AUTO_LOAD=1
    else
      export DOTFILES_SECRETS_AUTO_LOAD=0
    fi
  fi
}

dot_load_secrets_policy_env

cmd_secrets_init() {
  local src_dir
  src_dir="$(resolve_source_dir)"

  if [ -n "$src_dir" ] && [ -f "$src_dir/scripts/secrets/age-init.sh" ]; then
    exec bash "$src_dir/scripts/secrets/age-init.sh" "$@"
  fi

  local secrets_dir="$HOME/.config/chezmoi"
  local key_file="$secrets_dir/key.txt"

  mkdir -p "$secrets_dir"

  if [ -f "$key_file" ]; then
    ui_info "Age key already exists: $key_file"
    exit 0
  fi

  if ! has_command age-keygen; then
    die "age-keygen not found. Install 'age' first."
  fi

  age-keygen -o "$key_file"
  chmod 600 "$key_file"
  ui_ok "Age key created" "$key_file"
  ui_header "Public key"
  age-keygen -y "$key_file"
}

# The file that `dot secret new` makes; the one with the older name only when
# that is not there.
cmd_secrets_edit() {
  local secrets_dir="$HOME/.config/chezmoi" file
  [[ -f "$secrets_dir/key.txt" ]] || die "No age key found. Run: dot secret init"

  for file in "$secrets_dir/encrypted_secrets.env.age" "$secrets_dir/encrypted_secrets.age"; do
    [[ ! -f "$file" ]] || exec chezmoi edit-encrypted "$file"
  done
  die "There is no secrets file to edit. Run: dot secret new"
}

cmd_secrets_create() {
  run_script "scripts/secrets/create-secrets-file.sh" "Secrets creation script" "$@"
}

cmd_ssh_key() {
  run_script "scripts/secrets/encrypt-ssh-key.sh" "SSH key encryption script" "$@"
}

cmd_ssh_cert() {
  [[ "${1:-}" != revoke ]] || dot_check_options "dot secret cert remove" "" "$@"
  run_script "scripts/security/ssh-cert.sh" "SSH cert script" "$@"
}

cmd_secrets_provider() {
  local provider
  provider="$(dot_secrets_provider)"
  ui_info "Provider" "$provider"
}

# _secrets_read_value KEY: cmd_secrets_set's value from stdin, as it was given.
_secrets_read_value() {
  local more=""
  IFS= read -r -s -p "Value for $1: " value || true
  echo ""
  [[ ! -t 0 ]] || return 0
  if IFS= read -r more || [[ -n "$more" ]]; then
    die "Nothing was stored: the value for $1 has more than one line"
  fi
}

cmd_secrets_set() {
  local key="${1:-}" value="${2:-}"
  [[ -n "$key" ]] || dot_usage_error "missing argument" "dot secret set <KEY> [VALUE]"
  if [[ -n "$value" ]]; then
    ui_warn "Value on the command line" "it may be saved in shell history; omit it to be prompted"
  fi

  if [[ -z "$value" ]]; then
    _secrets_read_value "$key"
  fi
  [[ -n "$value" ]] || die "Empty value refused for key: $key"

  dot_secrets_set "$key" "$value" || die "Failed to store key: $key"
  ui_ok "Stored" "$key"
}

cmd_secrets_get() {
  local key="${1:-}" raw="${2:-}"
  [[ -n "$key" ]] || dot_usage_error "missing argument" "dot secret show <KEY> [--raw]"
  local value
  value="$(dot_secrets_get "$key" || true)"
  [[ -n "$value" ]] || die "Secret not found: $key"
  if [[ "$raw" == "--raw" ]]; then
    printf "%s\n" "$value"
  else
    ui_ok "$key" "***"
  fi
}

cmd_secrets_list() {
  local any=0
  while IFS= read -r key; do
    any=1
    printf "%s\n" "$key"
  done < <(dot_secrets_index_list)
  if [[ "$any" -eq 0 ]]; then
    ui_warn "No secrets indexed" "dot secret set <KEY> stores one, and asks for its value"
  fi
}

# _env_parse_args <args>: read `dot secret export`'s arguments into
# cmd_env_load's bucket and dialect (bash's dynamic scope).
_env_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --shell)
        dialect="${2:-posix}"
        shift 2
        ;;
      --shell=*)
        dialect="${1#*=}"
        shift
        ;;
      -*) die "Unknown flag: $1 (usage: dot secret export [<bucket>] [--shell posix|fish|nu])" ;;
      *)
        bucket="$1"
        shift
        ;;
    esac
  done
}

# _env_read_bucket <data file> <bucket>: cmd_env_load's keys and values, the
# bucket's keys that have a secret.
_env_read_bucket() {
  local key value
  while IFS= read -r key; do
    value="$(dot_secrets_get "$key" || true)"
    [[ -n "$value" ]] || continue
    keys+=("$key")
    values+=("$value")
  done < <(dot_secrets_bucket_keys "$1" "$2")
}

# The three writers print cmd_env_load's keys and values in one dialect.
# proofs/Dotfiles/Quote.lean proves that each shell reads every value back.
# Single quotes, not printf %q: zsh takes =word after an = for a command's
# path, and sh has no $'...'.
_env_print_posix() {
  local i quote="'" escaped="'\\''"
  for i in "${!keys[@]}"; do
    printf "export %s='%s'\n" "${keys[$i]}" "${values[$i]//$quote/$escaped}"
  done
}

_env_print_fish() {
  local i esc quote="'"
  for i in "${!keys[@]}"; do
    esc="${values[$i]//\\/\\\\}"
    esc="${esc//$quote/\\$quote}" # a literal \' here comes out as \\' in bash 3.2
    printf "set -gx %s '%s'\n" "${keys[$i]}" "$esc"
  done
}

# A NUON record for: load-env (dot secret export <bucket> --shell nu | from nuon)
_env_print_nu() {
  local i esc
  printf '{\n'
  for i in "${!keys[@]}"; do
    esc="${values[$i]//\\/\\\\}"
    esc="${esc//\"/\\\"}" # double-quote escaping
    printf '  "%s": "%s"\n' "${keys[$i]}" "$esc"
  done
  printf '}\n'
}

cmd_env_load() {
  # Usage: dot secret export [<bucket>] [--shell posix|fish|nu]
  # Emits shell code to set the bucket's secrets as env vars, in the target
  # shell's dialect so it works beyond POSIX:
  #   posix (default):  eval "$(dot secret export ai)"
  #   fish:             dot secret export ai --shell fish | source
  #   nu:               load-env (dot secret export ai --shell nu | from nuon)
  local bucket="ai" dialect="posix" data_file
  local -a keys=() values=()
  _env_parse_args "$@"

  data_file="$(dot_data_file)"
  [[ -f "$data_file" ]] || die "Missing data file: $data_file"
  _env_read_bucket "$data_file" "$bucket"
  [[ "${#keys[@]}" -gt 0 ]] || die "No secrets loaded for bucket: $bucket"

  case "$dialect" in
    posix | sh | bash | zsh) _env_print_posix ;;
    fish) _env_print_fish ;;
    nu | nushell) _env_print_nu ;;
    *) die "Unknown shell dialect: $dialect (want: posix|fish|nu)" ;;
  esac
}

cmd_secrets_load() {
  cmd_env_load "$@"
}

_secrets_usage() {
  cat <<'EOF'
Usage: secrets.sh <command> [args...]

Commands:
  secrets-init, secrets, secrets-create, ssh-key, ssh-cert, env,
  status, key-list
EOF
}

cmd_secrets() {
  local sub="${1:-edit}"
  if [[ $# -gt 0 ]]; then shift; fi
  case "$sub" in
    edit) cmd_secrets_edit "$@" ;;
    set) cmd_secrets_set "$@" ;;
    get) cmd_secrets_get "$@" ;;
    list) cmd_secrets_list "$@" ;;
    load) cmd_secrets_load "$@" ;;
    provider) cmd_secrets_provider "$@" ;;
    *)
      die "Usage: dot secret list|show|set|edit|export|provider show"
      ;;
  esac
}

cmd_env() {
  local sub="${1:-load}"
  if [[ $# -gt 0 ]]; then shift; fi
  case "$sub" in
    load) cmd_env_load "$@" ;;
    *) die "Usage: dot secret export <bucket>" ;;
  esac
}

# secrets_inventory status|key-list ARGS...
secrets_inventory() {
  # shellcheck source=secret/inventory.sh
  source "$SCRIPT_DIR/secret/inventory.sh"
  if [[ "$1" == status ]]; then cmd_secrets_status "$SECRETS_PROVIDER_FROM" "${@:2}"; else cmd_secrets_key_list "${@:2}"; fi
}

# Dispatch
top="${1:-}"
shift "$(($# > 0))"
case "$top" in
  --help | -h | help) _secrets_usage ;;
  "")
    _secrets_usage
    exit 1
    ;;
  secrets-init) cmd_secrets_init "$@" ;;
  secrets) cmd_secrets "$@" ;;
  secrets-create) cmd_secrets_create "$@" ;;
  status | key-list) secrets_inventory "$top" "$@" ;;
  ssh-key | ssh-cert) "cmd_${top/-/_}" "$@" ;;
  env) cmd_env "$@" ;;
  *)
    echo "Unknown secrets command: $top" >&2
    exit 1
    ;;
esac
