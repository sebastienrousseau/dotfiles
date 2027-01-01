#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: GH-881
# Regression: FEATURE-MATRIX coverage for the fleet.sh, registry.sh,
# patterns.sh, completion.sh, init.sh and manual.sh command groups.
#
# Two of these surfaces are security boundaries and get correspondingly
# sharp rows:
#
#   * `dot fleet apply` fans SSH out to every host in fleet.toml. Hostnames
#     are validated before any connection, and --dry-run must open none. The
#     rows drive a fixture fleet.toml through DOTFILES_FLEET_HOSTS and assert
#     an injection-shaped hostname is refused.
#   * `dot cli install` downloads and applies a third-party module. The
#     rows serve a registry over file:// from the sandbox and assert that a
#     sha256 mismatch is refused, that a non-HTTPS registry URL is refused,
#     and that install without --yes only previews.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/feature_matrix_lib.sh"

trap fm_sandbox_teardown EXIT
fm_sandbox_setup

fm_have_jq() { command -v jq >/dev/null 2>&1; }

# ── fleet: read-only surface ───────────────────────────────────────────────

# The status rows read hostname/uname and ask the sandbox's no-op `chezmoi`
# stub for drift, so the report is always rc 0 with drift "clean"; a real
# chezmoi leaking through would show up as "drifted".

test_fm_fleet_defaults_to_status() {
  test_start "fm_fleet"
  fm_run fleet
  fm_expect_rc 0
  test_start "fm_fleet_defaults_to_status"
  fm_expect_any "Fleet Node Status" "Node ID"
  test_start "fm_fleet_reports_drift_from_the_stub"
  fm_expect_out_matches 'Drift +clean'
}

test_fm_fleet_status() {
  test_start "fm_fleet_status"
  fm_run fleet status
  fm_expect_rc 0
  test_start "fm_fleet_status_reports_the_node"
  fm_expect_any "Node ID" "Namespace" "Version"
  test_start "fm_fleet_status_reports_drift_from_the_stub"
  fm_expect_out_matches 'Drift +clean'
}

test_fm_fleet_json() {
  test_start "fm_fleet_json"
  fm_run fleet --json
  fm_expect_rc 0
  test_start "fm_fleet_json_is_json"
  fm_expect_json
  test_start "fm_fleet_json_reports_drift_from_the_stub"
  fm_expect_out '"drift":"clean"'
}

test_fm_fleet_status_json() {
  test_start "fm_fleet_status_json"
  fm_run fleet status --json
  fm_expect_rc 0
  test_start "fm_fleet_status_json_is_json"
  fm_expect_json
  test_start "fm_fleet_status_json_has_the_node_fields"
  local missing="" k
  for k in node_id namespace version os drift; do
    [[ "$FM_OUT" == *"\"$k\""* ]] || missing="$missing $k"
  done
  if [[ -z "$missing" ]]; then
    fm_pass "all node fields present"
  else
    fm_fail "fleet status --json missing:$missing"
  fi
}

test_fm_config_fleet_node_id() {
  # node_id / namespace come from .chezmoidata.toml when set, else the
  # hostname. Whichever applies, the JSON must not report them empty.
  test_start "fm_config_fleet_node_id"
  fm_run fleet status --json
  fm_expect_rc 0
  test_start "fm_config_fleet_node_id_is_never_empty"
  if printf '%s' "$FM_OUT" | grep -Eq '"node_id":"[^"]+"' &&
    printf '%s' "$FM_OUT" | grep -Eq '"namespace":"[^"]+"'; then
    fm_pass "node_id and namespace both resolved"
  else
    fm_fail "node_id or namespace resolved empty"
  fi
}

test_fm_fleet_drift() {
  # The stub chezmoi prints no status, so the only honest verdict is clean.
  test_start "fm_fleet_drift"
  fm_run fleet drift
  fm_expect_rc 0
  test_start "fm_fleet_drift_reports"
  fm_expect_any "Fleet Drift Report" "drift"
  test_start "fm_fleet_drift_is_clean_under_the_stub"
  fm_expect_out "No drift detected"
}

test_fm_fleet_drift_history() {
  # The check above appended a clean entry; history must render it.
  fm_run fleet drift
  test_start "fm_fleet_drift_history"
  fm_run fleet drift history
  fm_expect_rc 0
  test_start "fm_fleet_drift_history_reads_the_log"
  fm_expect_out "Drift History"
  test_start "fm_fleet_drift_history_shows_the_clean_check"
  fm_expect_out_matches 'T[0-9:]+Z +clean'
}

test_fm_fleet_drift_predict() {
  fm_run fleet drift
  test_start "fm_fleet_drift_predict"
  fm_run fleet drift predict
  fm_expect_rc 0
  test_start "fm_fleet_drift_predict_reports"
  fm_expect_out "Drift Prediction"
  test_start "fm_fleet_drift_predict_counts_the_history"
  fm_expect_out_matches '[1-9][0-9]* checks recorded'
}

test_fm_fleet_drift_unknown() {
  test_start "fm_fleet_drift_unknown"
  fm_run fleet drift zzz-not-a-subcommand
  # An unknown word exits 127 with the one message, naming it (v0.2.548).
  fm_expect_rc 127
  test_start "fm_fleet_drift_unknown_message"
  fm_expect_stderr "dot: 'dot fleet drift zzz-not-a-subcommand' is not a command; run 'dot help fleet drift'"
}

test_fm_fleet_events() {
  # Emit more events than the count argument below asks for.
  local i
  for i in 1 2 3 4; do
    fm_run fleet status
  done
  test_start "fm_fleet_events"
  fm_run fleet log show
  fm_expect_rc 0
  test_start "fm_fleet_events_reads_the_event_log"
  fm_expect_out "Fleet Events (last 20)"
  test_start "fm_fleet_events_lists_the_status_events"
  fm_expect_out_matches 'status +[0-9]{4}-[0-9]{2}-[0-9]{2}T'
  test_start "fm_fleet_events_count_argument"
  fm_run fleet log show 3
  fm_expect_rc 0
  test_start "fm_fleet_events_count_argument_limits_the_listing"
  local shown
  shown="$(printf '%s\n' "$FM_OUT" | grep -Ec '[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]+Z')"
  if [[ "$FM_OUT" == *"(last 3)"* && "$shown" == "3" ]]; then
    fm_pass "3 events shown"
  else
    fm_fail "expected '(last 3)' with exactly 3 events, got $shown"
  fi
}

test_fm_fleet_events_empty() {
  rm -f "$XDG_STATE_HOME/dot/fleet/log.jsonl"
  test_start "fm_fleet_events_empty"
  fm_run fleet log show
  fm_expect_rc 0
  test_start "fm_fleet_events_empty_says_so"
  fm_expect_out "No fleet events recorded yet"
}

# The shipped .chezmoidata.toml has no [namespaces.*] table. Listing them
# used to leak grep's 1 through pipefail into the exit status after a
# correct report; the report must exit 0 with or without the table.
test_fm_fleet_namespace() {
  test_start "fm_fleet_namespace"
  fm_run fleet namespace
  fm_expect_rc 0
  test_start "fm_fleet_namespace_reports_the_active_namespace"
  fm_expect_out "Fleet Namespace"
  test_start "fm_fleet_namespace_resolves_the_default"
  fm_expect_out_matches 'Active +default'
}

test_fm_fleet_ns_alias() {
  test_start "fm_fleet_ns_alias"
  fm_run fleet ns show
  fm_expect_rc 0
  test_start "fm_fleet_ns_alias_matches_namespace"
  fm_expect_out "Fleet Namespace"
  test_start "fm_fleet_ns_alias_resolves_the_default"
  fm_expect_out_matches 'Active +default'
}

test_fm_fleet_namespace_set() {
  # Writes .chezmoidata.toml — drive the sandbox copy.
  local repo
  repo="$(fm_repo_copy)"
  local data="$repo/defaults/.chezmoidata.toml"

  # The case a fresh checkout is actually in: no top-level `namespace` key.
  # cmd_fleet_namespace used to rewrite only when the key was already there
  # while reporting success either way, so `dot fleet namespace set X` was a
  # silent no-op on the shipped file. It now inserts the key, as `dot config profile
  # set` does for `profile`.
  test_start "fm_fleet_namespace_set_reports_success_without_the_key"
  grep -q '^namespace = ' "$data" && sed -i.bak '/^namespace = /d' "$data"
  fm_run_bin "$repo/bin/dot" fleet namespace set fm-engineering
  fm_expect_rc 0
  test_start "fm_fleet_namespace_set_writes_the_missing_key"
  if grep -q '^namespace = "fm-engineering"' "$data"; then
    fm_pass "key inserted at the top level"
  else
    fm_fail "namespace set reported success without writing the key"
  fi

  # The rewrite path: with the key present (the row above just inserted it),
  # the value must be replaced in place rather than duplicated.
  test_start "fm_fleet_namespace_set"
  fm_run_bin "$repo/bin/dot" fleet namespace set fm-engineering
  fm_expect_rc 0
  test_start "fm_fleet_namespace_set_persists"
  if [[ "$(grep -c '^namespace = "fm-engineering"' "$data")" == "1" ]]; then
    fm_pass "written to the copy, exactly once"
  else
    fm_fail "namespace not persisted exactly once: $(grep -c '^namespace = ' "$data") key(s)"
  fi
  test_start "fm_fleet_namespace_set_is_visible_to_show"
  fm_run_bin "$repo/bin/dot" fleet namespace
  fm_expect_out "fm-engineering"
  test_start "fm_fleet_namespace_set_did_not_touch_the_checkout"
  if [[ "$(<"$REPO_ROOT/defaults/.chezmoidata.toml")" == *fm-engineering* ]]; then
    fm_fail "the real checkout was modified"
  else
    fm_pass "checkout untouched"
  fi
}

test_fm_fleet_namespace_set_invalid() {
  local repo
  repo="$(fm_repo_copy)"
  # A namespace is interpolated into paths and TOML, so shell metacharacters
  # must be refused rather than sanitised.
  test_start "fm_fleet_namespace_set_invalid"
  fm_run_bin "$repo/bin/dot" fleet namespace set 'bad name'
  fm_expect_rc 1
  test_start "fm_fleet_namespace_set_invalid_message"
  fm_expect_any "Invalid namespace" "only alphanumeric"
  test_start "fm_fleet_namespace_set_missing_name"
  fm_run_bin "$repo/bin/dot" fleet namespace set
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_fleet_namespace_set_missing_name_usage"
  fm_expect_stderr "usage: dot fleet namespace set <name>"
  test_start "fm_fleet_namespace_unknown_subcommand"
  fm_run fleet namespace zzz-not-a-subcommand
  fm_expect_rc 64
  test_start "fm_fleet_namespace_unknown_subcommand_usage"
  fm_expect_stderr "usage: dot fleet namespace list | set <name>"
}

test_fm_fleet_enforce() {
  # Reads the checkout's agent-profiles.json through jq (the file's other
  # enforce rows already require jq).
  test_start "fm_fleet_enforce"
  fm_run fleet policy show
  fm_expect_rc 0
  test_start "fm_fleet_enforce_reports_the_mode"
  fm_expect_out "RBAC Enforcement"
  test_start "fm_fleet_enforce_mode_is_advisory_or_strict"
  fm_expect_out_matches 'Mode +(advisory|strict)'
}

test_fm_fleet_enforce_set() {
  if ! fm_have_jq; then
    test_start "fm_fleet_enforce_set"
    test_skip "jq is not installed"
    return 0
  fi
  local repo
  repo="$(fm_repo_copy)"
  test_start "fm_fleet_enforce_set"
  fm_run_bin "$repo/bin/dot" fleet policy set strict
  fm_expect_rc 0
  test_start "fm_fleet_enforce_set_persists"
  local mode
  mode="$(jq -r '.rbac.enforcement' \
    "$repo/defaults/dot_config/dotfiles/agent-profiles.json" 2>/dev/null)"
  if [[ "$mode" == "strict" ]]; then
    fm_pass "enforcement=strict in the copy"
  else
    fm_fail "enforcement not persisted (got '$mode')"
  fi
  fm_run_bin "$repo/bin/dot" fleet policy set advisory
  test_start "fm_fleet_enforce_set_round_trips"
  mode="$(jq -r '.rbac.enforcement' \
    "$repo/defaults/dot_config/dotfiles/agent-profiles.json" 2>/dev/null)"
  if [[ "$mode" == "advisory" ]]; then
    fm_pass "enforcement=advisory again"
  else
    fm_fail "enforcement did not round trip (got '$mode')"
  fi
}

test_fm_fleet_enforce_set_invalid() {
  local repo
  repo="$(fm_repo_copy)"
  test_start "fm_fleet_enforce_set_invalid"
  fm_run_bin "$repo/bin/dot" fleet policy set zzz-not-a-mode
  fm_expect_rc 1
  test_start "fm_fleet_enforce_set_invalid_message"
  fm_expect_any "Invalid enforcement mode" "advisory or strict"
  test_start "fm_fleet_enforce_set_missing_mode"
  fm_run_bin "$repo/bin/dot" fleet policy set
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_fleet_enforce_set_missing_mode_usage"
  fm_expect_stderr "usage: dot fleet policy set <advisory|strict>"
  test_start "fm_fleet_enforce_unknown_subcommand"
  fm_run fleet policy zzz
  fm_expect_rc 127
  test_start "fm_fleet_enforce_unknown_subcommand_usage"
  fm_expect_stderr "'dot fleet policy zzz' is not a command"
}

# ── fleet apply ────────────────────────────────────────────────────────────

fm_fleet_hosts_fixture() {
  local f="$FM_SANDBOX/work/fleet.toml"
  cat >"$f" <<'TOML'
[hosts.laptop]
ssh = "user@laptop.local"
profile = "workstation"

[hosts.server]
ssh = "user@server.local"
profile = "minimal"
TOML
  printf '%s\n' "$f"
}

test_fm_fleet_apply_dry_run() {
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_fleet_apply_dry_run"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --dry-run
  fm_expect_rc 0
  test_start "fm_fleet_apply_dry_run_lists_every_host"
  if [[ "$FM_OUT" == *"laptop"* && "$FM_OUT" == *"server"* ]]; then
    fm_pass "both hosts resolved"
  else
    fm_fail "dry run did not list both hosts"
  fi
  test_start "fm_fleet_apply_dry_run_opens_no_connections"
  fm_expect_any "no SSH connections opened" "Dry-run"
}

test_fm_fleet_apply_host_cmd() {
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_fleet_apply_host_cmd"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --dry-run \
    --host laptop --cmd "uptime" --jobs 2
  fm_expect_rc 0
  test_start "fm_fleet_apply_host_filters_to_one_host"
  if [[ "$FM_OUT" == *"laptop"* && "$FM_OUT" != *"server"* ]]; then
    fm_pass "only the named host was resolved"
  else
    fm_fail "--host did not filter the host list"
  fi
  test_start "fm_fleet_apply_cmd_overrides_the_default"
  fm_expect_out "uptime"
  test_start "fm_fleet_apply_jobs_is_reported"
  fm_expect_out "2"
}

test_fm_fleet_apply_host_unknown() {
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_fleet_apply_host_unknown"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --dry-run --host zzz-nohost
  fm_expect_rc 1
  test_start "fm_fleet_apply_host_unknown_message"
  fm_expect_any "host not found" "zzz-nohost"
  test_start "fm_fleet_apply_rejects_unknown_flag"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --zzz-not-a-flag
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_fleet_apply_unknown_flag_message"
  fm_expect_stderr "unknown option '--zzz-not-a-flag' for 'dot fleet apply'"
}

test_fm_fleet_apply_verify_hosts() {
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_fleet_apply_verify_hosts"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --verify-hosts --dry-run
  # --dry-run short-circuits before the known_hosts check, so this is the
  # flag-parsing row; the refusal itself is asserted below.
  fm_expect_rc 0
  test_start "fm_fleet_apply_verify_hosts_is_accepted"
  fm_expect_any "Dry-run" "Fleet apply"
}

test_fm_fleet_apply_rejects_injection_hostname() {
  # A hostname carrying shell metacharacters must abort the whole apply
  # before any connection — the round-2 audit's injection finding.
  local hosts="$FM_SANDBOX/work/fleet-bad.toml"
  cat >"$hosts" <<'TOML'
[hosts.evil]
ssh = "user@host; touch /tmp/fm-pwned"
profile = "workstation"
TOML
  rm -f /tmp/fm-pwned
  test_start "fm_fleet_apply_rejects_injection_hostname"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply
  fm_expect_rc 1
  test_start "fm_fleet_apply_injection_message"
  fm_expect_any "invalid ssh target" "only [a-zA-Z0-9._@:+/-]"
  test_start "fm_fleet_apply_injection_had_no_side_effect"
  if [[ -e /tmp/fm-pwned ]]; then
    fm_fail "the injected command executed"
    rm -f /tmp/fm-pwned
  else
    fm_pass "no side effect"
  fi
}

test_fm_fleet_apply_no_hosts() {
  test_start "fm_fleet_apply_no_hosts"
  DOTFILES_FLEET_HOSTS="$FM_SANDBOX/work/no-such-fleet.toml" \
    fm_run fleet apply --dry-run
  fm_expect_rc 1
  test_start "fm_fleet_apply_no_hosts_message"
  fm_expect_any "no hosts file" "fleet.toml"
}

test_fm_fleet_apply_help() {
  test_start "fm_fleet_apply_help"
  fm_run fleet apply --help
  fm_expect_rc 0
  test_start "fm_fleet_apply_help_is_rendered"
  fm_expect_any "dot fleet" "Summary"
}

test_fm_fleet_push_alias() {
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_fleet_push_alias"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet push -n
  fm_expect_rc 0
  test_start "fm_fleet_push_alias_matches_apply"
  fm_expect_any "Fleet apply" "Dry-run"
}

test_fm_env_dotfiles_fleet_hosts() {
  # The env var must select the hosts file that is read.
  local hosts="$FM_SANDBOX/work/fleet-alt.toml"
  cat >"$hosts" <<'TOML'
[hosts.fm-alt-host]
ssh = "user@alt.example"
profile = "alt"
TOML
  test_start "fm_env_dotfiles_fleet_hosts"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --dry-run
  fm_expect_rc 0
  test_start "fm_env_dotfiles_fleet_hosts_reads_that_file"
  fm_expect_out "fm-alt-host"
}

test_fm_config_fleet_toml() {
  # Each [hosts.<name>] stanza contributes its ssh target and profile.
  local hosts
  hosts="$(fm_fleet_hosts_fixture)"
  test_start "fm_config_fleet_toml"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --dry-run
  fm_expect_rc 0
  test_start "fm_config_fleet_toml_parses_ssh_and_profile"
  if [[ "$FM_OUT" == *"user@laptop.local"* && "$FM_OUT" == *"workstation"* ]]; then
    fm_pass "ssh target and profile both parsed"
  else
    fm_fail "fleet.toml stanza fields not surfaced"
  fi
}

test_fm_fleet_apply_ssh_fanout() {
  # The real fan-out, against a recording ssh stub: one invocation per host,
  # keep-alive options, and `--` before the target.
  local hosts="$FM_SANDBOX/work/fleet-fanout.toml" log="$FM_SANDBOX/work/ssh-fanout.log"
  cat >"$hosts" <<'TOML'
[hosts.alpha]
ssh = "user@alpha.test"
[hosts.beta]
ssh = "user@beta.test"
TOML
  rm -f "$log"
  fm_stub ssh "printf '%s\\n' \"\$*\" >>'$log'; echo ok"
  test_start "fm_fleet_apply_ssh_fanout"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --cmd true --jobs 2
  fm_expect_rc 0
  test_start "fm_fleet_apply_ssh_fanout_reaches_every_host"
  fm_expect_any "2 ok"
  test_start "fm_fleet_apply_ssh_fanout_terminates_options"
  if grep -q -- '-- user@alpha.test export PATH="$HOME/.local/bin:$PATH"; true' "$log" 2>/dev/null &&
    grep -q -- '-- user@beta.test export PATH="$HOME/.local/bin:$PATH"; true' "$log" 2>/dev/null &&
    grep -q 'ServerAliveInterval=' "$log" 2>/dev/null; then
    fm_pass "ssh got --, the target and keep-alives"
  else
    fm_fail "unexpected ssh argv: $(cat "$log" 2>/dev/null)"
  fi
  rm -f "$FM_SANDBOX/bin/ssh"
}

test_fm_fleet_apply_jobs_invalid() {
  # --jobs 0 used to spin the throttle loop forever.
  local hosts="$FM_SANDBOX/work/fleet-jobs.toml"
  printf '[hosts.alpha]\nssh = "user@alpha.test"\n' >"$hosts"
  for jobs in 0 many -1; do
    test_start "fm_fleet_apply_jobs_invalid_${jobs//-/neg}"
    DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --cmd true --jobs "$jobs"
    # A usage error: exit 64 (dot_usage_error, v0.2.548), was 2.
    fm_expect_rc 64
    test_start "fm_fleet_apply_jobs_invalid_${jobs//-/neg}_message"
    fm_expect_stderr "--jobs expects a positive integer, got '$jobs'"
  done
}

test_fm_fleet_apply_rejects_option_target() {
  # A target ssh would parse as an option, and a host name that would
  # escape the temp dir, are refused before any connection.
  local hosts="$FM_SANDBOX/work/fleet-opt.toml" log="$FM_SANDBOX/work/ssh-opt.log"
  rm -f "$log"
  fm_stub ssh "echo called >>'$log'"
  printf '[hosts.evil]\nssh = "-F/nonexistent"\n' >"$hosts"
  test_start "fm_fleet_apply_rejects_option_target"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --cmd true
  fm_expect_rc 1
  test_start "fm_fleet_apply_option_target_message"
  fm_expect_any "no leading '-'"
  printf '[hosts.../victim]\nssh = "user@alpha.test"\n' >"$hosts"
  test_start "fm_fleet_apply_rejects_path_host_name"
  DOTFILES_FLEET_HOSTS="$hosts" fm_run fleet apply --cmd true
  fm_expect_rc 1
  test_start "fm_fleet_apply_refused_targets_never_ssh"
  if [[ -e "$log" ]]; then
    fm_fail "ssh was invoked for a refused target"
  else
    fm_pass "no ssh invocation"
  fi
  rm -f "$FM_SANDBOX/bin/ssh"
}

test_fm_fleet_help() {
  # `dot fleet help` is the command list; the bare form is `status`
  # (test_fm_fleet_defaults_to_status) and `--help` is intercepted by bin/dot.
  test_start "fm_fleet_help"
  fm_run fleet help
  fm_expect_rc 0
  test_start "fm_fleet_help_prints_the_command_list"
  fm_expect_out "Fleet Commands"
  test_start "fm_fleet_help_lists_the_subcommands"
  fm_expect_out_matches 'apply +SSH out'
}

test_fm_fleet_unknown() {
  # Like every other group (v0.2.548, ADR-020 N10): an unknown subcommand
  # exits 127 with the one message, which names the words and points at
  # `dot help fleet`; that command list names the subcommands.
  test_start "fm_fleet_unknown"
  fm_run fleet zzz-not-a-subcommand
  fm_expect_rc 127
  test_start "fm_fleet_unknown_names_the_subcommand"
  fm_expect_stderr "'dot fleet zzz-not-a-subcommand' is not a command"
  test_start "fm_fleet_unknown_points_at_the_command_list"
  fm_expect_stderr "run 'dot help fleet'"
  test_start "fm_fleet_unknown_lists_the_subcommands"
  fm_run help fleet
  if [[ "$FM_RC" == 0 ]] && printf '%s' "$FM_OUT" | grep -Eq 'dot fleet apply +[A-Z]'; then
    fm_pass
  else
    fm_fail "command list does not name apply"
  fi
}

# ── registry ───────────────────────────────────────────────────────────────
#
# A registry index and a module tarball are served from the sandbox over
# file://, so no row needs the network.

fm_registry_fixture() {
  local dir="$FM_SANDBOX/work/registry"
  if [[ -f "$dir/index.json" ]]; then
    printf '%s\n' "$dir/index.json"
    return 0
  fi
  mkdir -p "$dir/module/dot_config"
  printf 'fm module payload\n' >"$dir/module/dot_config/fm-demo.conf"
  (cd "$dir" && tar -czf module.tgz module)
  local sha
  sha="$(shasum -a 256 "$dir/module.tgz" 2>/dev/null | cut -d' ' -f1)"
  [[ -n "$sha" ]] || sha="$(sha256sum "$dir/module.tgz" | cut -d' ' -f1)"
  cat >"$dir/index.json" <<JSON
{
  "version": 1,
  "updated": "2026-01-01T00:00:00Z",
  "modules": [
    {
      "name": "fm-demo-mod",
      "description": "Feature-matrix fixture module",
      "repo": "https://example.com/fm-demo-mod",
      "tags": ["fixture", "rust"],
      "maintainer": "fm@example.com",
      "version": "1.0.0",
      "archive_url": "file://$dir/module.tgz",
      "sha256": "$sha"
    }
  ]
}
JSON
  printf '%s\n' "$dir/index.json"
}

# The index cache is keyed by URL and kept for six hours, so a row that wants
# a fresh fetch from the same URL has to drop it first. (Pointing
# DOTFILES_REGISTRY_URL somewhere else no longer serves the previous
# registry's index — that was a reported bug, now fixed and pinned by
# tests/unit/dot-cli/test_dot_registry_cache_per_url.sh.)
fm_registry_clear_cache() {
  rm -f "$XDG_CACHE_HOME"/dotfiles/registry/index-*.json
}

# The file:// fixture indexes are unsigned; a local index is only accepted
# that way with this override. Signature checks are pinned by
# tests/unit/dot-cli/test_registry_index_trust.sh.
export DOTFILES_REGISTRY_UNSIGNED=1

fm_registry_url() {
  local index
  index="$(fm_registry_fixture)"
  printf 'file://%s\n' "$index"
}

test_fm_registry_url() {
  test_start "fm_registry_url"
  fm_run cli registry show
  fm_expect_rc 0
  test_start "fm_registry_url_prints_a_url"
  fm_expect_any "https://" "file://"
}

test_fm_registry_list() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_list"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_list"
  DOTFILES_REGISTRY_URL="$url" fm_run cli list --available
  fm_expect_rc 0
  test_start "fm_registry_list_shows_the_module"
  fm_expect_out "fm-demo-mod"
}

test_fm_registry_list_empty() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_list_empty"
    test_skip "jq is not installed"
    return 0
  fi
  local empty="$FM_SANDBOX/work/registry-empty.json"
  printf '{"version":1,"updated":"2026-01-01T00:00:00Z","modules":[]}\n' >"$empty"
  test_start "fm_registry_list_empty"
  DOTFILES_REGISTRY_URL="file://$empty" fm_run cli list --available
  fm_expect_rc 0
  test_start "fm_registry_list_empty_says_so"
  fm_expect_any "no modules published" "REGISTRY.md"
}

test_fm_registry_search() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_search"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_search"
  DOTFILES_REGISTRY_URL="$url" fm_run cli list --available rust
  fm_expect_rc 0
  test_start "fm_registry_search_matches_on_tag"
  fm_expect_out "fm-demo-mod"
  test_start "fm_registry_search_no_match_is_empty"
  DOTFILES_REGISTRY_URL="$url" fm_run cli list --available zzz-no-such-module
  fm_expect_rc 0
  if [[ "$FM_OUT" == *"fm-demo-mod"* ]]; then
    fm_fail "a non-matching query still returned the module"
  else
    fm_pass "no false match"
  fi
}

test_fm_registry_search_usage() {
  # `dot cli list --available` with no term lists, so the route's search
  # usage is reached directly.
  test_start "fm_registry_search_usage"
  fm_run_route registry registry search
  fm_expect_rc 64
  test_start "fm_registry_search_usage_message"
  fm_expect_any "missing query" "search"
}

test_fm_registry_info() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_info"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_info"
  DOTFILES_REGISTRY_URL="$url" fm_run cli show fm-demo-mod
  fm_expect_rc 0
  test_start "fm_registry_info_prints_the_metadata"
  if [[ "$FM_OUT" == *"1.0.0"* && "$FM_OUT" == *"sha256"* ]]; then
    fm_pass "version and digest both shown"
  else
    fm_fail "info did not print version and sha256"
  fi
}

test_fm_registry_info_unknown() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_info_unknown"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_info_unknown"
  DOTFILES_REGISTRY_URL="$url" fm_run cli show zzz-no-such-module
  fm_expect_rc 1
  test_start "fm_registry_info_unknown_message"
  fm_expect_any "module not found" "zzz-no-such-module"
  test_start "fm_registry_info_missing_name"
  DOTFILES_REGISTRY_URL="$url" fm_run cli show
  fm_expect_rc 64
}

test_fm_registry_install_dry_run() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_install_dry_run"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_install_dry_run"
  DOTFILES_REGISTRY_URL="$url" fm_run cli install fm-demo-mod --dry-run
  fm_expect_rc 0
  test_start "fm_registry_install_dry_run_verifies_the_digest"
  fm_expect_any "Verified" "fm-demo-mod"
  test_start "fm_registry_install_dry_run_only_previews"
  fm_expect_any "Preview only" "rerun with --yes"
  test_start "fm_registry_install_dry_run_installed_nothing"
  if [[ -d "$XDG_DATA_HOME/dotfiles/modules/fm-demo-mod" ]]; then
    fm_fail "a preview installed the module"
  else
    fm_pass "nothing installed"
  fi
}

test_fm_registry_install_yes() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_install_yes"
    test_skip "jq is not installed"
    return 0
  fi
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_install_yes"
  DOTFILES_REGISTRY_URL="$url" fm_run cli install fm-demo-mod --yes
  fm_expect_rc 0
  test_start "fm_registry_install_yes_reports_installed"
  fm_expect_any "Installed" "fm-demo-mod"
  test_start "fm_registry_install_yes_materialises_the_module"
  if [[ -d "$XDG_DATA_HOME/dotfiles/modules/fm-demo-mod" ]]; then
    fm_pass "module unpacked under XDG_DATA_HOME"
  else
    fm_fail "module directory not created"
  fi
}

test_fm_registry_install_sha_mismatch() {
  fm_registry_clear_cache
  if ! fm_have_jq; then
    test_start "fm_registry_install_sha_mismatch"
    test_skip "jq is not installed"
    return 0
  fi
  # Supply-chain gate: an archive whose digest does not match the index must
  # be refused outright.
  local dir="$FM_SANDBOX/work/registry"
  fm_registry_fixture >/dev/null
  local bad="$FM_SANDBOX/work/registry-badsha.json"
  sed 's/"sha256": "[0-9a-f]*"/"sha256": "0000000000000000000000000000000000000000000000000000000000000000"/' \
    "$dir/index.json" >"$bad"
  test_start "fm_registry_install_sha_mismatch"
  DOTFILES_REGISTRY_URL="file://$bad" fm_run cli install fm-demo-mod --yes
  fm_expect_rc 1
  test_start "fm_registry_install_sha_mismatch_message"
  fm_expect_any "SHA-256 mismatch" "integrity" "validation"
}

test_fm_registry_install_errors() {
  fm_registry_clear_cache
  test_start "fm_registry_install_errors_missing_name"
  fm_run cli install
  fm_expect_rc 64
  test_start "fm_registry_install_errors_missing_name_message"
  fm_expect_any "missing module name" "install"
  if fm_have_jq; then
    local url
    url="$(fm_registry_url)"
    test_start "fm_registry_install_errors_unknown_module"
    DOTFILES_REGISTRY_URL="$url" fm_run cli install zzz-no-such-module
    fm_expect_rc 1
    test_start "fm_registry_install_errors_unknown_option"
    DOTFILES_REGISTRY_URL="$url" fm_run cli install fm-demo-mod --zzz-not-an-option
    fm_expect_rc 64
  fi
}

test_fm_registry_installed() {
  if ! fm_have_jq; then
    test_start "fm_registry_installed"
    test_skip "jq is not installed"
    return 0
  fi
  # Plant an installed.json of our own so the listing has a module it must
  # show regardless of whether the install rows ran first.
  local mod="$XDG_DATA_HOME/dotfiles/modules/fm-installed-fixture"
  mkdir -p "$mod"
  printf '{"name":"fm-installed-fixture","version":"2.3.4","description":"planted by the matrix"}\n' \
    >"$mod/installed.json"
  test_start "fm_registry_installed"
  fm_run cli list
  fm_expect_rc 0
  test_start "fm_registry_installed_no_breakage"
  fm_expect_no_forbidden
  test_start "fm_registry_installed_lists_the_module"
  fm_expect_out "fm-installed-fixture"
  test_start "fm_registry_installed_shows_its_version"
  fm_expect_out "v2.3.4"
  rm -rf "$mod"
}

test_fm_cli_part_off() {
  test_start "fm_cli_part_off_is_a_preview_first"
  fm_run cli remove fleet
  fm_expect_rc 0
  fm_expect_out "Preview only"
  test_start "fm_cli_part_off"
  fm_run cli remove fleet --yes
  fm_expect_rc 0
  fm_run fleet list
  fm_expect_rc 127
  test_start "fm_cli_part_off_help_says_so"
  fm_run help fleet
  fm_expect_out "is switched off"
}

test_fm_cli_part_on() {
  test_start "fm_cli_part_on"
  fm_run cli install fleet --yes
  fm_expect_rc 0
  fm_run help fleet
  fm_expect_rc 0
  fm_expect_no_forbidden
}

test_fm_registry_set_url() {
  local url
  url="$(fm_registry_url)"
  test_start "fm_registry_set_url"
  fm_run cli registry set "$url"
  fm_expect_rc 0
  test_start "fm_registry_set_url_persists_to_registry_toml"
  fm_expect_file "$XDG_CONFIG_HOME/dotfiles/registry.toml"
  test_start "fm_registry_set_url_is_read_back"
  fm_run cli registry show
  fm_expect_out "$url"
}

test_fm_registry_set_url_invalid() {
  # The index is unsigned, so HTTPS (or file:// for local testing) is the
  # only transport that gives integrity. Plain HTTP must be refused.
  test_start "fm_registry_set_url_invalid"
  fm_run cli registry set http://insecure.example/registry.json
  fm_expect_rc 1
  test_start "fm_registry_set_url_invalid_message"
  fm_expect_any "must use https" "https://"
  test_start "fm_registry_set_url_missing_url"
  fm_run cli registry set
  fm_expect_rc 64
}

test_fm_config_registry_toml() {
  local url
  url="$(fm_registry_url)"
  mkdir -p "$XDG_CONFIG_HOME/dotfiles"
  printf 'url = "%s"\n' "$url" >"$XDG_CONFIG_HOME/dotfiles/registry.toml"
  test_start "fm_config_registry_toml"
  fm_run cli registry show
  fm_expect_rc 0
  test_start "fm_config_registry_toml_url_key_is_honoured"
  fm_expect_out "$url"
}

test_fm_env_dotfiles_registry_url() {
  # The env var must win over the persisted config file.
  local url
  url="$(fm_registry_url)"
  mkdir -p "$XDG_CONFIG_HOME/dotfiles"
  printf 'url = "https://config-file.example/registry.json"\n' \
    >"$XDG_CONFIG_HOME/dotfiles/registry.toml"
  test_start "fm_env_dotfiles_registry_url"
  DOTFILES_REGISTRY_URL="$url" fm_run cli registry show
  fm_expect_rc 0
  test_start "fm_env_dotfiles_registry_url_overrides_the_config_file"
  fm_expect_out "$url"
  rm -f "$XDG_CONFIG_HOME/dotfiles/registry.toml"
}

test_fm_registry_help() {
  test_start "fm_registry_help"
  fm_run cli list --available --help
  fm_expect_rc 0
  test_start "fm_registry_help_lists_subcommands"
  fm_expect_any "list" "search" "install"
}

test_fm_registry_unknown() {
  # `dot cli list --available <word>` searches for the word, so the route's
  # unknown-subcommand error is reached directly.
  test_start "fm_registry_unknown"
  fm_run_route registry registry zzz-not-a-subcommand
  fm_expect_rc 1
  test_start "fm_registry_unknown_message"
  fm_expect_any "Unknown subcommand" "zzz-not-a-subcommand"
}

# ── patterns ───────────────────────────────────────────────────────────────

fm_pattern_fixture() {
  mkdir -p "$XDG_CONFIG_HOME/ai/patterns"
  printf '# FM demo pattern\n\nSteer like a fixture.\n' \
    >"$XDG_CONFIG_HOME/ai/patterns/fm-demo.md"
}

test_fm_patterns_list() {
  fm_pattern_fixture
  test_start "fm_patterns_list"
  fm_run ai pattern list
  fm_expect_rc 0
  test_start "fm_patterns_list_shows_the_pattern"
  fm_expect_out "fm-demo"
  test_start "fm_patterns_defaults_to_list"
  fm_run ai pattern
  fm_expect_out "fm-demo"
}

test_fm_patterns_view() {
  fm_pattern_fixture
  test_start "fm_patterns_view"
  fm_run ai pattern show fm-demo
  fm_expect_rc 0
  test_start "fm_patterns_view_renders_the_body"
  fm_expect_any "Steer like a fixture" "FM demo pattern"
}

test_fm_patterns_view_missing() {
  test_start "fm_patterns_view_missing"
  fm_run ai pattern show
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_patterns_view_missing_message"
  fm_expect_stderr "missing pattern name"
  test_start "fm_patterns_view_missing_usage"
  fm_expect_stderr "usage: dot ai pattern show <name>"
  test_start "fm_patterns_view_unknown_pattern"
  fm_run ai pattern show zzz-no-such-pattern
  fm_expect_rc 1
  test_start "fm_patterns_view_unknown_pattern_message"
  fm_expect_any "Pattern not found" "zzz-no-such-pattern"
}

test_fm_patterns_edit() {
  fm_pattern_fixture
  fm_stub fm-pattern-editor "printf '%s\\n' \"\$1\" >'$FM_SANDBOX/pattern-edited'"
  test_start "fm_patterns_edit"
  EDITOR="$FM_SANDBOX/bin/fm-pattern-editor" fm_run ai pattern edit fm-demo
  # The stub editor exits 0 and `patterns edit` returns its status.
  fm_expect_rc 0
  test_start "fm_patterns_edit_opens_the_pattern_file"
  if [[ -s "$FM_SANDBOX/pattern-edited" ]] &&
    grep -q 'fm-demo.md' "$FM_SANDBOX/pattern-edited"; then
    fm_pass "editor received the pattern path"
  else
    fm_fail "\$EDITOR was not called with the pattern file"
  fi
  rm -f "$FM_SANDBOX/pattern-edited"
}

test_fm_patterns_edit_missing() {
  test_start "fm_patterns_edit_missing"
  fm_run ai pattern edit
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_patterns_edit_missing_message"
  fm_expect_stderr "missing pattern name"
  test_start "fm_patterns_edit_missing_usage"
  fm_expect_stderr "usage: dot ai pattern edit <name>"
}

test_fm_patterns_unknown() {
  test_start "fm_patterns_unknown"
  # Not a verb of `ai pattern`: it must stop at 127, never reach `dot ai`,
  # which would send the words to a model as a prompt.
  fm_run ai pattern zzz-not-a-subcommand
  fm_expect_rc 127
  test_start "fm_patterns_unknown_prints_usage"
  fm_expect_any "is not a command" "dot help ai pattern"
}

test_fm_env_xdg_config_home() {
  # Patterns live under XDG_CONFIG_HOME/ai/patterns; point that elsewhere and
  # the listing must follow.
  local alt="$FM_SANDBOX/work/altconfig"
  mkdir -p "$alt/ai/patterns"
  printf '# alt\n' >"$alt/ai/patterns/fm-alt-pattern.md"
  test_start "fm_env_xdg_config_home"
  XDG_CONFIG_HOME="$alt" fm_run ai pattern list
  fm_expect_rc 0
  test_start "fm_env_xdg_config_home_relocates_the_pattern_dir"
  fm_expect_out "fm-alt-pattern"
}

# ── completion ─────────────────────────────────────────────────────────────

fm_assert_completion() {
  local shell="$1"
  shift
  test_start "fm_completion_${shell}"
  fm_run cli completion show "$shell"
  if [[ "$FM_RC" -ne 0 ]]; then
    fm_fail "dot cli completion show $shell exited $FM_RC"
    return 0
  fi
  local needle
  for needle in "$@"; do
    if [[ "$FM_OUT" != *"$needle"* ]]; then
      fm_fail "completion output lacks '$needle'"
      return 0
    fi
  done
  fm_pass "generated"
}

test_fm_completion_bash() { fm_assert_completion bash "complete -F _dot dot"; }
test_fm_completion_zsh() { fm_assert_completion zsh "#compdef dot" "_describe"; }
test_fm_completion_pwsh() { fm_assert_completion pwsh "Register-ArgumentCompleter"; }
test_fm_completion_fish() { fm_assert_completion fish "complete -c dot"; }

test_fm_completion_nu() {
  fm_assert_completion nu 'export extern "dot"' 'nu-complete dot'
  test_start "fm_completion_nushell_alias"
  fm_run cli completion show nushell
  fm_expect_rc 0
  test_start "fm_completion_nushell_alias_matches_nu"
  fm_expect_out 'export extern "dot"'
}

test_fm_completion_covers_the_registry() {
  # Completions are generated from the plugin manifests, so every domain
  # appears in every dialect. `doctor` is the canary.
  local shell
  for shell in bash zsh fish nu pwsh; do
    test_start "fm_completion_covers_the_registry_${shell}"
    fm_run cli completion show "$shell"
    if [[ "$FM_OUT" == *"doctor"* ]]; then
      fm_pass
    else
      fm_fail "'doctor' missing from the $shell completion"
    fi
  done
}

test_fm_completion_usage() {
  test_start "fm_completion_usage"
  fm_run cli completion show
  fm_expect_rc 0
  test_start "fm_completion_usage_lists_the_shells"
  fm_expect_any "bash|zsh|fish|nu|pwsh" "Usage: dot cli completion show"
}

test_fm_completion_unknown() {
  test_start "fm_completion_unknown"
  fm_run cli completion show zzz-not-a-shell
  fm_expect_rc 1
  test_start "fm_completion_unknown_message"
  fm_expect_any "unknown shell" "bash|zsh|fish|nu|pwsh"
}

# ── init ───────────────────────────────────────────────────────────────────
#
# Every row is --dry-run or an argument rejection: a real init clones a
# remote repo and applies it over $HOME.

test_fm_init_dry_run() {
  test_start "fm_init_dry_run"
  fm_run config init alice --dry-run
  fm_expect_rc 0
  test_start "fm_init_dry_run_resolves_the_github_url"
  fm_expect_out "https://github.com/alice/dotfiles.git"
  test_start "fm_init_dry_run_makes_no_changes"
  fm_expect_any "Dry-run" "no changes made"
}

test_fm_init_owner_repo() {
  test_start "fm_init_owner_repo"
  fm_run config init alice/configs -n
  fm_expect_rc 0
  test_start "fm_init_owner_repo_resolves_the_url"
  fm_expect_out "https://github.com/alice/configs.git"
}

test_fm_init_url_no_apply() {
  test_start "fm_init_url_no_apply"
  fm_run config init https://example.com/repo.git --dry-run --no-apply
  fm_expect_rc 0
  test_start "fm_init_url_no_apply_passes_the_url_through"
  fm_expect_out "https://example.com/repo.git"
  test_start "fm_init_url_no_apply_reports_apply_disabled"
  fm_expect_any "Apply after?" "no"
}

test_fm_init_reject_http() {
  # Plain HTTP would let a MITM choose the code that then runs with the
  # user's privileges.
  test_start "fm_init_reject_http"
  fm_run config init http://insecure.example/repo.git
  fm_expect_rc 2
  test_start "fm_init_reject_http_message"
  fm_expect_any "refusing plain HTTP" "HTTPS"
  test_start "fm_init_reject_metacharacters"
  fm_run config init 'bad;name'
  fm_expect_rc 2
  test_start "fm_init_reject_metacharacters_message"
  fm_expect_any "invalid user" "only [A-Za-z0-9._-]"
  test_start "fm_init_reject_bad_owner_repo"
  fm_run config init 'owner/repo;rm'
  fm_expect_rc 2
}

test_fm_init_usage() {
  test_start "fm_init_usage"
  fm_run config init
  fm_expect_rc 64
  test_start "fm_init_usage_message"
  fm_expect_any "missing <github-user|owner/repo|url>" "init"
  test_start "fm_init_usage_unknown_flag"
  fm_run config init --zzz-not-a-flag
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_init_usage_unknown_flag_message"
  fm_expect_stderr "unknown option '--zzz-not-a-flag' for 'dot config init'"
  test_start "fm_init_usage_too_many_args"
  fm_run config init alice bob
  fm_expect_rc 1
  test_start "fm_init_usage_too_many_args_message"
  fm_expect_any "Too many arguments" "bob"
}

test_fm_init_help() {
  test_start "fm_init_help"
  fm_run config init --help
  fm_expect_rc 0
  test_start "fm_init_help_is_rendered"
  fm_expect_any "dot config init" "Summary"
}

test_fm_smoke_init_apply() { fm_smoke init; }
test_fm_smoke_env_dotfiles_noninteractive() { fm_smoke init; }

# ── manual ─────────────────────────────────────────────────────────────────

fm_manual_offline_fixture() {
  local dir="$XDG_DATA_HOME/dotfiles/manual"
  mkdir -p "$dir"
  printf 'FM MANUAL OFFLINE BODY\n' >"$dir/dotfiles.txt"
  printf '%s\n' "$dir"
}

test_fm_manual_text_offline() {
  fm_manual_offline_fixture >/dev/null
  test_start "fm_manual_text_offline"
  fm_run help --manual text --offline
  fm_expect_rc 0
  test_start "fm_manual_text_offline_pipes_the_body"
  fm_expect_out "FM MANUAL OFFLINE BODY"
}

test_fm_manual_download_offline() {
  fm_manual_offline_fixture >/dev/null
  local prev="$PWD"
  mkdir -p "$FM_SANDBOX/work/manual-dl"
  cd "$FM_SANDBOX/work/manual-dl" || return 0
  test_start "fm_manual_download_offline"
  fm_run help --manual download text --offline
  fm_expect_rc 0
  test_start "fm_manual_download_offline_saves_the_file"
  fm_expect_file "$FM_SANDBOX/work/manual-dl/dotfiles.txt"
  cd "$prev" || return 0
}

test_fm_manual_offline_missing() {
  test_start "fm_manual_offline_missing"
  fm_run help --manual pdf --offline
  fm_expect_rc 1
  test_start "fm_manual_offline_missing_names_the_path"
  fm_expect_any "offline copy not found" "dotfiles.pdf"
  test_start "fm_manual_local_missing"
  # --local resolves the build under the dispatcher's own source tree, so
  # against the real checkout this depends on whether the developer has run
  # tools/docs/build-manual.sh. Drive it through the sandbox repo copy, which
  # carries no _build/, so the "missing" case is the one under test.
  local repo
  repo="$(fm_repo_copy)"
  fm_run_bin "$repo/bin/dot" help --manual text --local
  fm_expect_rc 1
  test_start "fm_manual_local_missing_points_at_the_builder"
  fm_expect_any "local build not found" "build-manual.sh"
}

test_fm_manual_help() {
  test_start "fm_manual_help"
  fm_run help --manual --help
  fm_expect_rc 0
  test_start "fm_manual_help_is_rendered"
  fm_expect_any "dot help --manual" "manual" "Summary"
}

test_fm_env_xdg_data_home() {
  # The offline manual is looked up under XDG_DATA_HOME.
  local alt="$FM_SANDBOX/work/altdata"
  mkdir -p "$alt/dotfiles/manual"
  printf 'FM ALT DATA MANUAL\n' >"$alt/dotfiles/manual/dotfiles.txt"
  test_start "fm_env_xdg_data_home"
  XDG_DATA_HOME="$alt" fm_run help --manual text --offline
  fm_expect_rc 0
  test_start "fm_env_xdg_data_home_relocates_the_offline_copy"
  fm_expect_out "FM ALT DATA MANUAL"
}

test_fm_env_pager() {
  # The text manual is piped through $PAGER.
  fm_manual_offline_fixture >/dev/null
  fm_stub fm-pager "printf 'PAGED:'; cat \"\$@\""
  test_start "fm_env_pager"
  PAGER="$FM_SANDBOX/bin/fm-pager" fm_run help --manual text --offline
  fm_expect_rc 0
  test_start "fm_env_pager_receives_the_manual"
  fm_expect_out "PAGED:"
}

test_fm_smoke_manual_open() { fm_smoke manual; }
test_fm_smoke_env_dotfiles_manual_url() { fm_smoke manual; }

# ── run ────────────────────────────────────────────────────────────────────

echo ""
echo "── FEATURE-MATRIX: fleet, registry, patterns, completion, init, manual ──"
echo ""

test_fm_fleet_defaults_to_status
test_fm_fleet_status
test_fm_fleet_json
test_fm_fleet_status_json
test_fm_config_fleet_node_id
test_fm_fleet_drift
test_fm_fleet_drift_history
test_fm_fleet_drift_predict
test_fm_fleet_drift_unknown
test_fm_fleet_events
test_fm_fleet_events_empty
test_fm_fleet_namespace
test_fm_fleet_ns_alias
test_fm_fleet_namespace_set
test_fm_fleet_namespace_set_invalid
test_fm_fleet_enforce
test_fm_fleet_enforce_set
test_fm_fleet_enforce_set_invalid
test_fm_fleet_apply_dry_run
test_fm_fleet_apply_host_cmd
test_fm_fleet_apply_host_unknown
test_fm_fleet_apply_verify_hosts
test_fm_fleet_apply_rejects_injection_hostname
test_fm_fleet_apply_no_hosts
test_fm_fleet_apply_help
test_fm_fleet_push_alias
test_fm_env_dotfiles_fleet_hosts
test_fm_config_fleet_toml
test_fm_fleet_apply_ssh_fanout
test_fm_fleet_apply_jobs_invalid
test_fm_fleet_apply_rejects_option_target
test_fm_fleet_unknown
test_fm_registry_url
test_fm_registry_list
test_fm_registry_list_empty
test_fm_registry_search
test_fm_registry_search_usage
test_fm_registry_info
test_fm_registry_info_unknown
test_fm_registry_install_dry_run
test_fm_registry_install_yes
test_fm_registry_install_sha_mismatch
test_fm_registry_install_errors
test_fm_registry_installed
test_fm_cli_part_off
test_fm_cli_part_on
test_fm_registry_set_url
test_fm_registry_set_url_invalid
test_fm_config_registry_toml
test_fm_env_dotfiles_registry_url
test_fm_registry_help
test_fm_registry_unknown
test_fm_patterns_list
test_fm_patterns_view
test_fm_patterns_view_missing
test_fm_patterns_edit
test_fm_patterns_edit_missing
test_fm_patterns_unknown
test_fm_env_xdg_config_home
test_fm_completion_bash
test_fm_completion_zsh
test_fm_completion_fish
test_fm_completion_pwsh
test_fm_completion_nu
test_fm_completion_covers_the_registry
test_fm_completion_usage
test_fm_completion_unknown
test_fm_init_dry_run
test_fm_init_owner_repo
test_fm_init_url_no_apply
test_fm_init_reject_http
test_fm_init_usage
test_fm_init_help
test_fm_smoke_init_apply
test_fm_smoke_env_dotfiles_noninteractive
test_fm_manual_text_offline
test_fm_manual_download_offline
test_fm_manual_offline_missing
test_fm_manual_help
test_fm_env_xdg_data_home
test_fm_env_pager
test_fm_smoke_manual_open
test_fm_smoke_env_dotfiles_manual_url

fm_finish
