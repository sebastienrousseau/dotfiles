#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2030,SC2031,SC2034,SC2317,SC2329
# proofs/Dotfiles/Names.lean says which names are taken for a path or an
# argument, and proves that none leads out of its directory. Here the real
# checks take or refuse them.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"
source "$REPO_ROOT/tests/framework/proof_vectors.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/proof-names.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/config" XDG_DATA_HOME="$WORK/data"
export XDG_STATE_HOME="$WORK/state" XDG_CACHE_HOME="$WORK/cache" NO_COLOR=1 DOTFILES_SHOW_LOGO=0
mkdir -p "$HOME"
# In another locale [a-z] takes letters such as é too, as the model says.
export LC_ALL=C
source "$REPO_ROOT/lib/dot/sdk.sh"
source "$REPO_ROOT/lib/dot/log.sh"
source "$REPO_ROOT/lib/dot/hooks.sh"
source "$REPO_ROOT/lib/dot/fleet-hosts.sh"
source "$REPO_ROOT/plugins/theme/libexec/sync/state.sh"
source "$REPO_ROOT/plugins/theme/libexec/sync/transaction.sh"
source "$REPO_ROOT/plugins/cli/libexec/registry.sh"
source "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh"
set +e
# What each goes on to with a name it has taken.
_theme_txn_acquire_lock() { return 77; }
_registry_module_metadata() { return 77; }
_err() { :; }
THEMES_FILE="$WORK/none"

# takes KIND NAME: the check of that kind, 0 when it takes the name.
takes() {
  case "$1" in
    domain) dot_log_path "$2" ;;
    host) fleet_host_check "$2" there ;;
    target) fleet_host_check here "$2" ;;
    secret) dot_secrets_valid_key "$2" ;;
    variable) dot_secrets_valid_env_key "$2" ;;
    theme) _validate_theme_name "$2" ;;
    module) (_registry_install "$2") || [[ $? == 77 ]] ;;
    operation) DOT_THEME_OPERATION_ID="$2" _theme_txn_begin a b c 0 || [[ $? == 77 ]] ;;
    sdk) (validate_name "$2") ;;
  esac >/dev/null 2>&1
}
name_row() { printf '%s\t%s\t%s\n' "$1" "$2" "$(takes "$1" "$2" && echo yes || echo no)"; }
test_start "a_name_is_taken_when_the_model_takes_it"
proof_replay names name_row

hook_row() {
  local ran=no script="$WORK/plugins/ai/libexec/$1"
  rm -rf "${WORK:?}/plugins"
  # There to be run, wherever the name leads, as far as it can be made.
  if mkdir -p "$(dirname "$script")" 2>/dev/null && [[ ! -d "$script" ]]; then
    [[ "$script" == */ ]] || echo "echo ran" >"$script"
  fi
  [[ "$(_DOT_SRC="$WORK" _dot_hook_one post-apply ai "libexec/$1" summary 2>/dev/null)" != *ran* ]] || ran=yes
  printf '%s\t%s\n' "$1" "$ran"
}
test_start "a_hook_runs_when_the_model_runs_it"
proof_replay names-hooks hook_row

print_summary
