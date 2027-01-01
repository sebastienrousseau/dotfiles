#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Behavioural tests targeting the F1 core mutation survivors across:
#   plugins/doctor/libexec/rollback.sh
#   plugins/secret/libexec/secret/secrets_provider.sh
#   plugins/secret/libexec/secrets.sh
#   bin/dot
#   plugins/cli/libexec/registry.sh
# shellcheck disable=SC1090,SC1091,SC2034
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/core-mut-kills.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# --- 1. plugins/doctor/libexec/rollback.sh:418 (missing backup/source dir) & :587 (interactive y) ---
test_start "rollback_restore_file_rejects_missing_backup_dir"
(
  export HOME="$WORK/rb_home"
  export XDG_DATA_HOME="$HOME/.local/share"
  export XDG_STATE_HOME="$HOME/.local/state"
  mkdir -p "$HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME"
  DRY_RUN=0 FORCE=0
  rb_copy="$WORK/rollback.sh"
  rb_ops="$REPO_ROOT/scripts/ops"
  : >"$rb_copy"
  while IFS= read -r line; do
    [[ "$line" == 'main "$@"' ]] && continue
    [[ "$line" == *'SCRIPT_DIR='* ]] && line="SCRIPT_DIR=\"$rb_ops\""
    printf '%s\n' "$line" >>"$rb_copy"
  done <"$REPO_ROOT/plugins/doctor/libexec/rollback.sh"
  source "$rb_copy"
  restore_file "$WORK/no_such_backup/foo" "$HOME/foo" "$WORK/no_such_backup" >/dev/null 2>&1
)
assert_equals 1 $? "restore_file returns 1 when backup dir cannot be resolved"

test_start "rollback_interactive_yes_proceeds"
mkdir -p "$WORK/rb_int/.local/share" "$WORK/rb_int/.local/state"
export XDG_RUNTIME_DIR="$WORK" # the rollback lock is here, not the machine's
printf 'restored-content\n' >"$WORK/rb_int/.zshrc"
HOME="$WORK/rb_int" XDG_DATA_HOME="$WORK/rb_int/.local/share" XDG_STATE_HOME="$WORK/rb_int/.local/state" \
  NO_COLOR=1 bash "$REPO_ROOT/plugins/doctor/libexec/rollback.sh" backup >/dev/null 2>&1
printf 'broken-content\n' >"$WORK/rb_int/.zshrc"
HOME="$WORK/rb_int" XDG_DATA_HOME="$WORK/rb_int/.local/share" XDG_STATE_HOME="$WORK/rb_int/.local/state" \
  NO_COLOR=1 at_terminal y bash "$REPO_ROOT/plugins/doctor/libexec/rollback.sh" rollback-to 1 >/dev/null 2>&1
assert_equals 0 $? "interactive y exits 0"
assert_equals "restored-content" "$(cat "$WORK/rb_int/.zshrc")" "interactive y restores the backed-up file"

# --- 2. plugins/secret/libexec/secret/secrets_provider.sh:51,164,206 ---
test_start "secrets_provider_plain_enc_detect_and_errors"
(
  mkdir -p "$WORK/sec_bin" "$WORK/sec_store"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$WORK/sec_bin/age"
  printf '#!/usr/bin/env bash\necho Linux\n' >"$WORK/sec_bin/uname"
  chmod +x "$WORK/sec_bin/age" "$WORK/sec_bin/uname"
  : >"$WORK/sec_age.key"
  PATH="$WORK/sec_bin"
  DOT_SECRETS_AGE_KEY="$WORK/sec_age.key"
  DOT_SECRETS_STORE_DIR="$WORK/sec_store"
  DOTFILES_SECRETS_PROVIDER=""
  source "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh"
  prov="$(dot_secrets_provider)"
  rc=$?
  [[ "$rc" -eq 0 && "$prov" == "plain-enc" ]] || exit 11
  if dot_secrets_get_plain_enc "missing_key" >/dev/null 2>&1; then exit 12; fi
  # 1, a failure, and not 3, which says the provider has no such secret.
  rc=0
  DOTFILES_SECRETS_PROVIDER="bogus_provider" dot_secrets_get "mykey" >/dev/null 2>&1 || rc=$?
  [[ "$rc" -eq 1 ]] || exit 13
)
assert_equals 0 $? "plain-enc detect returns 0; missing key and unknown provider return non-zero"

# --- 3. plugins/secret/libexec/secrets.sh:55 (existing DOTFILES_SECRETS_AUTO_LOAD preserved) ---
test_start "secrets_policy_does_not_overwrite_existing_auto_load_env"
(
  mkdir -p "$WORK/sec_cfg"
  export HOME="$WORK/sec_cfg"
  export XDG_CONFIG_HOME="$HOME/.config"
  export DOTFILES_SECRETS_AUTO_LOAD="1"
  # A file, not `source <(…)`: macOS's bash 3.2 can stop at the first part of
  # a pipe and leave the function undefined.
  sed -e "s|dirname \"\${BASH_SOURCE\[0\]}\"|printf '%s' '$REPO_ROOT/plugins/secret/libexec'|" \
    -e '/^case "\$top" in$/,$d' "$REPO_ROOT/plugins/secret/libexec/secrets.sh" >"$WORK/secrets.sh"
  source "$WORK/secrets.sh"
  printf '[secrets.policy]\nauto_load = false\n' >"$WORK/policy.toml"
  dot_data_file() { printf '%s\n' "$WORK/policy.toml"; }
  dot_load_secrets_policy_env
  [[ "$DOTFILES_SECRETS_AUTO_LOAD" == "1" ]] || exit 1
  unset DOTFILES_SECRETS_AUTO_LOAD
  dot_load_secrets_policy_env
  [[ "$DOTFILES_SECRETS_AUTO_LOAD" == "0" ]] || exit 2
)
assert_equals 0 $? "the policy sets DOTFILES_SECRETS_AUTO_LOAD, but not over a value already there"

# --- 4. bin/dot:80 (skip candidate lacking lib/dot/ui.sh) ---
test_start "bin_dot_resolves_grandparent_when_parent_lacks_ui_sh"
mkdir -p "$WORK/dot_tree/a/b"
ln -s "$REPO_ROOT/lib" "$WORK/dot_tree/lib"
ln -s "$REPO_ROOT/plugins" "$WORK/dot_tree/plugins"
cp "$REPO_ROOT/bin/dot" "$WORK/dot_tree/a/b/dot"
chmod +x "$WORK/dot_tree/a/b/dot"
out="$(HOME="$WORK/dot_home" CHEZMOI_SOURCE_DIR="" NO_COLOR=1 bash "$WORK/dot_tree/a/b/dot" version --json 2>&1)"
rc=$?
assert_equals 0 "$rc" "bin/dot skips candidate without lib/dot/ui.sh and finds grandparent"
assert_contains '"name":"dot"' "$out" "prints dot version JSON"

# --- bin/dot:108 (a source directory without lib/dot/ui.sh) ---
test_start "bin_dot_does_not_source_a_ui_sh_that_is_not_there"
mkdir -p "$WORK/bare/bin" "$WORK/bare_home/.dotfiles"
cp "$REPO_ROOT/bin/dot" "$WORK/bare/bin/dot"
out="$(HOME="$WORK/bare_home" CHEZMOI_SOURCE_DIR="" NO_COLOR=1 bash "$WORK/bare/bin/dot" help 2>&1)" || true
assert_not_contains "ui.sh" "$out" "an incomplete source directory takes the fallback"

# --- 5. plugins/cli/libexec/registry.sh:290 (empty module archive fails) ---
test_start "mise_s_name_for_this_machine"
platform_of() (
  uname() { if [[ "$1" == -s ]]; then echo "$SYSTEM"; else echo "$MACHINE"; fi; }
  SYSTEM="$1" MACHINE="$2"
  source "$REPO_ROOT/lib/dot/verified-download.sh"
  _dot_mise_platform
)
assert_equals "macos-arm64 linux-arm64 linux-x64" \
  "$(platform_of Darwin arm64) $(platform_of Linux aarch64) $(platform_of Linux x86_64)" "system and processor"

test_start "registry_extract_rejects_empty_module_archive"
mkdir -p "$WORK/empty_src/mod" "$WORK/empty_dst"
tar -czf "$WORK/empty.tar.gz" -C "$WORK/empty_src" mod
(
  source "$REPO_ROOT/plugins/cli/libexec/registry.sh"
  _registry_extract "$WORK/empty.tar.gz" "$WORK/empty_dst" >/dev/null 2>&1
)
rc=$?
assert_equals 1 "$rc" "empty module archive returns 1"

test_summary
