#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# Each case fails on one fault of the full mutation run of 2026-12-29 that no
# test noticed: a changed operator, a failure reported as success.
# shellcheck disable=SC1090,SC1091,SC2016,SC2034,SC2329
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/trace_env.sh"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/faults.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/home/.config" "$WORK/state" "$WORK/bin"
export HOME="$WORK/home" XDG_CONFIG_HOME="$WORK/home/.config" XDG_STATE_HOME="$WORK/state"
export XDG_DATA_HOME="$WORK/home/.local/share" XDG_CACHE_HOME="$WORK/cache" XDG_RUNTIME_DIR="$WORK"
export NO_COLOR=1

# ── lib/dot/log.sh ──────────────────────────────────────────────────────────
printf '#!/bin/sh\ncase "$1" in +%%s%%N) echo "${NANO:?}" ;; +%%s) echo 1700000009 ;; *) echo 2026 ;; esac\n' >"$WORK/bin/date"
chmod +x "${WORK:?}/bin/date"

test_start "old_bash_gets_a_random_trace_id"
id="$(unset SRANDOM DOT_TRACE_ID && source "$REPO_ROOT/lib/dot/log.sh" && printf '%s' "$DOT_TRACE_ID")"
assert_equals "12" "$(printf '%s' "$id" | tr -dc '0-9a-f' | wc -c | tr -d ' ')" "of 12 hex digits, not the process id and the time"

now_ms() { (source "$REPO_ROOT/lib/dot/log.sh" && unset EPOCHREALTIME && PATH="$WORK/bin:$PATH" NANO="$1" dot_now_ms); }
test_start "old_bash_gets_the_time_in_milliseconds"
assert_equals "1700000000123" "$(now_ms 1700000000123456789)" "from date's nanoseconds"
assert_equals "1700000009000" "$(now_ms 991700000000123456789)" "or its seconds, when that is no time"

test_start "a_checkpoint_that_cannot_be_written_fails"
(
  source "$REPO_ROOT/lib/dot/log.sh"
  _dot_agent_checkpoint_write() { return 3; }
  dot_agent_checkpoint_create ask
)
assert_equals "3" "$?" "with the writer's own status"

# ── bin/dot ─────────────────────────────────────────────────────────────────
mkdir -p "$WORK/bare/bin"
trace_copy "$REPO_ROOT/bin/dot" "$WORK/bare/bin/dot"
test_start "dot_alone_prints_no_colour_into_a_pipe"
out="$(env -u NO_COLOR -u CHEZMOI_SOURCE_DIR bash "$WORK/bare/bin/dot" version 2>&1)"
assert_contains "Dotfiles Version" "$out" "without its library it still has a version"
assert_not_contains $'\033' "$out" "in plain text"

test_start "help_shows_a_command_s_examples"
topic="$(awk -F'|' '$3 != "" { print $1; exit }' "$REPO_ROOT/lib/dot/data/help-details.txt")"
example="$(awk -F'|' '$3 != "" { print $3; exit }' "$REPO_ROOT/lib/dot/data/help-details.txt")"
out="$(bash "$REPO_ROOT/bin/dot" help "$topic" 2>&1)"
assert_contains "$(printf '%b\n' "$example" | tail -n 1)" "$out" "dot help $topic"

# ── install.sh ──────────────────────────────────────────────────────────────
test_start "a_tag_that_names_no_commit_is_not_verified"
git init -q "$WORK/repo"
(
  source "$REPO_ROOT/install.sh"
  signed_by_maintainer() { :; }
  git() { [[ "$2" == HEAD ]] && echo abc; }
  set +e
  verify_release_tag "$WORK/repo" v9.9.9 signers
)
assert_equals "1" "$?" "though its signature is good"

# ── plugins/cli/libexec/registry.sh ─────────────────────────────────────────
registry() { (set +e && source "$REPO_ROOT/plugins/cli/libexec/registry.sh" && "$@"); }
test_start "an_unsigned_index_has_a_cache_of_its_own"
plain() { [[ "$(_registry_cache_file file:///x)" == *"$(_registry_cache_key file:///x)"* ]]; }
DOTFILES_REGISTRY_UNSIGNED='' registry plain
assert_equals "0" "$?" "a signed one is kept under its address"
DOTFILES_REGISTRY_UNSIGNED=1 registry plain
assert_equals "1" "$?" "an unsigned one is not"

test_start "a_module_archive_over_50_mib_is_refused"
big() {
  _registry_curl() { dd if=/dev/zero of="$2" bs=1 count=1 seek=52428800 2>/dev/null; }
  _dot_sha256_file() { echo same; }
  _registry_download_archive https://x "$WORK/big" same m >/dev/null 2>&1
}
registry big
assert_equals "1" "$?" "though its checksum is right"

test_start "an_index_with_another_shape_gives_no_module"
shape() {
  _registry_require_jq() { :; }
  _registry_fetch() { echo '{"modules":[{"name":"m"}]}' >"$WORK/index" && echo "$WORK/index"; }
  _registry_validate_index() { return 1; }
  _registry_module_metadata m >/dev/null 2>&1
}
registry shape
assert_equals "1" "$?" "and fails"

# ── plugins/fleet, plugins/config ───────────────────────────────────────────
mkdir -p "$WORK/src/plugins" "$XDG_STATE_HOME/dot/fleet"
trace_copy "$REPO_ROOT/lib" "$WORK/src/"
trace_copy "$REPO_ROOT/plugins/fleet" "$WORK/src/plugins/"
printf 'profile = "work"\nnamespace = "blue"\n[namespaces.blue]\n[namespaces.green]\n[features]\nzsh = true\nnvim = false\ntheme = "dark"\n' >"$WORK/src/.chezmoidata.toml"
fleet() { bash "$WORK/src/plugins/fleet/libexec/fleet.sh" "$@" 2>&1; }
if command -v jq >/dev/null 2>&1; then
  test_start "fleet_events_warn_only_about_trouble"
  for status in ok clean drift; do
    printf '{"time":"t","event":"fleet_%s","data":{"status":"%s","node_id":"n"}}\n' "$status" "$status"
  done >"$XDG_STATE_HOME/dot/fleet/log.jsonl"
  events="$(fleet events 3)"
  assert_equals "2 1" "$(grep -c '✓' <<<"$events") $(grep -c '⚠.*drift' <<<"$events")" "not about a clean run"
fi

test_start "fleet_namespace_marks_the_active_one"
assert_equals "blue" "$(fleet namespace | awk '/\[active\]/ { print $2 }')" "and no other"

test_start "profile_json_keeps_true_false_and_text_apart"
out="$(
  source "$REPO_ROOT/plugins/config/libexec/config.sh"
  set +e
  _host_profile() { :; }
  _profile_show "$WORK/src/.chezmoidata.toml" --json
  echo "rc=$?"
)"
assert_equals '{"schema":"config/profile.v1","profile":"work","features":{"zsh":true,"nvim":false,"theme":"dark"}}
rc=0' "$out" "and succeeds"

# ── plugins/secret ──────────────────────────────────────────────────────────
printf '#!/bin/sh\nexit 44\n' >"$WORK/bin/security"
chmod +x "${WORK:?}/bin/security"
secret() { (PATH="$WORK/bin:$PATH" DOT_SECRETS_AGE_KEY="$WORK/no-key" DOT_SECRETS_STORE_DIR="$WORK/store" && source "$REPO_ROOT/plugins/secret/libexec/secret/secrets_provider.sh" && "$@"); }
mkdir -p "$WORK/store" && : >"$WORK/store/k.age"
test_start "a_mac_uses_its_keychain"
out="$(DOTFILES_SECRETS_PROVIDER='' OSTYPE=darwin24 secret dot_secrets_provider)"
assert_equals "0 macos-keychain" "$? $out" "and says so with success"
test_start "a_secret_that_is_not_there_is_a_failure"
secret dot_secrets_get_macos k
assert_equals "1" "$?" "in the keychain"
secret dot_secrets_get_plain_enc k
assert_equals "1" "$?" "and with no key to open the file"

# ── plugins/doctor/libexec/rollback.sh, plugins/theme/libexec/switch.sh ────────────────────────
test_start "a_backup_that_leads_elsewhere_is_not_restored"
backup="$XDG_DATA_HOME/dotfiles/backups/backup_20260101_000000"
mkdir -p "$backup" "$WORK/elsewhere" "$HOME/dir"
echo planted >"$WORK/elsewhere/file"
echo mine >"$HOME/dir/file"
ln -s "$WORK/elsewhere" "$backup/dir"
out="$(bash "$REPO_ROOT/plugins/doctor/libexec/rollback.sh" --dry-run restore dir/file 2>&1)"
assert_contains "Path traversal detected" "$out" "a link out of the backup is refused"
assert_not_contains "Would restore" "$out" "before anything is planned"
bash "$REPO_ROOT/plugins/doctor/libexec/rollback.sh" --force restore dir/file >/dev/null 2>&1
assert_equals "mine" "$(cat "$HOME/dir/file")" "and the file is as it was"

mkdir -p "$WORK/theme/.theme-manifest"
printf 'elsewhere\n' >"$WORK/theme/.chezmoiroot"
printf 'theme = "one-dark"\n' >"$WORK/theme/.chezmoidata.toml"
printf '[themes.one-dark]\nfamily = "one"\nmode = "dark"\n' >"$WORK/theme/.theme-manifest/themes.toml"
theme() { CHEZMOI_SOURCE_DIR="$WORK/theme" bash "$REPO_ROOT/plugins/theme/libexec/switch.sh" "$@" 2>&1 </dev/null; }
test_start "a_chezmoiroot_that_is_not_there_is_not_followed"
assert_contains "one-dark" "$(theme current)" "the files beside it are used"

test_start "two_theme_commands_in_one_word_are_no_command"
out="$(theme "list set")"
assert_equals "127" "$?" "dot theme \"list set\""
assert_not_contains "_theme_cmd_" "$out" "which is not run"

# ── lib/dot/verified-download.sh ────────────────────────────────────────────
printf '#!/bin/sh\nexit 1\n' >"$WORK/bin/mise"
chmod +x "${WORK:?}/bin/mise"
attest() { (source "$REPO_ROOT/lib/dot/verified-download.sh" && set +e && PATH="$WORK/bin:$PATH" && "$@" 2>/dev/null); }
test_start "a_file_that_cannot_be_checked_is_not_attested"
attest dot_attested_sha256 o/r 1.0.0 asset
assert_equals "1" "$?" "when mise cannot lock it"
TMPDIR="$WORK/none" attest dot_attested_sha256 o/r 1.0.0 asset
assert_equals "1" "$?" "nor without a place to work in"
TMPDIR="$WORK/none" attest dot_mise_install_attested o/r 1.0.0 asset asset
assert_equals "1" "$?" "and it is not installed"
attest _dot_attest "$WORK/none" o/r 1.0.0 asset
assert_equals "1" "$?" "nor when that place is gone"

test_summary
