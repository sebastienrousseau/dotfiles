#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# Regression for: GH-881
# Regression: FEATURE-MATRIX coverage for the state-handling half of the
# diagnostics.sh command group — snapshot, attest, rollback, drift, history,
# benchmark, restore, load-bench, chaos, teleport, bundle, secret-audit,
# metrics, smoke-test and intelligence — plus the environment variables that
# redirect where each of them reads and writes.
#
# Split out of test_feature_matrix_diagnostics.sh: together the two halves
# ran for five minutes in one file, which serialises the whole regression
# suite. The scoring commands (doctor / health / security-score / score) stay
# in the sibling file; everything that reads or writes local state lives here,
# so the two run concurrently under `test_runner.sh --jobs auto`.
#
# Every row pins the exact exit code the sandbox produces and asserts on
# output or files the command must produce. The two rows that time an
# interactive zsh (benchmark, load-bench) skip — with a message, not a widened
# code — when the runner has no zsh, which is the one host fact these
# commands cannot work without.

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../.." && pwd)}"
source "$SCRIPT_DIR/../framework/feature_matrix_lib.sh"

trap fm_sandbox_teardown EXIT
fm_sandbox_setup
# git-reset and restore change a checkout: never this one.
fm_sandbox_isolate || {
  echo "could not copy the checkout into the sandbox" >&2
  exit 1
}

# fm_expect_attest_rc — workstation-attestation.sh needs jq and refuses
# before doing anything else without it. Both outcomes are exact contracts:
# rc=0 with jq, rc=1 plus the message without. The runner's toolbox decides
# which one applies, not the command.
fm_expect_attest_rc() {
  if command -v jq >/dev/null 2>&1; then
    fm_expect_rc 0
  else
    fm_expect_rc 1
    fm_expect_err "jq is required"
  fi
}

# fm_expect_file_under <dir> <name> — assert a file called <name> exists
# somewhere below <dir>.
fm_expect_file_under() {
  if find "$1" -type f -name "$2" 2>/dev/null | grep -q .; then
    fm_pass "$2 under $1"
  else
    fm_fail "no $2 under $1"
  fi
}

# ── snapshot ───────────────────────────────────────────────────────────────

test_fm_snapshot_writes_a_snapshot() {
  test_start "fm_snapshot"
  fm_run doctor snapshot new
  fm_expect_rc 0
  test_start "fm_snapshot_writes_a_snapshot"
  fm_expect_out "Snapshot"
}

test_fm_snapshot_baseline() {
  test_start "fm_snapshot_baseline"
  fm_run doctor snapshot new -b
  fm_expect_rc 0
  test_start "fm_snapshot_baseline_writes_baseline_json"
  fm_expect_file "$XDG_STATE_HOME/dot/config/snapshots/baseline.json"
  # -f overwrites an existing baseline rather than refusing.
  test_start "fm_snapshot_baseline_force"
  fm_run doctor snapshot new -b -f
  fm_expect_rc 0
}

test_fm_env_xdg_state_home() {
  # Every snapshot/attestation/log write must land under XDG_STATE_HOME, which
  # is what keeps this whole suite off the developer's machine.
  test_start "fm_env_xdg_state_home"
  fm_run doctor snapshot new
  fm_expect_rc 0
  test_start "fm_env_xdg_state_home_receives_the_write"
  if find "$XDG_STATE_HOME/dot/config/snapshots" -name 'snapshot_*.json' 2>/dev/null |
    grep -q .; then
    fm_pass "snapshot written under XDG_STATE_HOME"
  else
    fm_fail "no snapshot under $XDG_STATE_HOME/dot/config/snapshots"
  fi
}

# ── attest ─────────────────────────────────────────────────────────────────

test_fm_attest_reports_the_workstation() {
  test_start "fm_attest"
  fm_run attest
  fm_expect_attest_rc
  test_start "fm_attest_reports"
  fm_expect_out "--- Workstation Attestation ---"
  test_start "fm_attest_reports_version"
  fm_expect_out_matches 'Version +[0-9]+\.[0-9]+\.[0-9]+'
  test_start "fm_attest_writes_default_attestation"
  fm_expect_file "$XDG_STATE_HOME/dot/attest/attestations/workstation-attestation.json"
}

test_fm_attest_json() {
  test_start "fm_attest_json"
  fm_run attest --json
  fm_expect_attest_rc
  test_start "fm_attest_json_is_json"
  fm_expect_json
  test_start "fm_attest_json_has_platform"
  fm_expect_out '"platform"'
  test_start "fm_attest_json_has_version"
  fm_expect_out '"dotfiles_version"'
}

test_fm_attest_missing_value() {
  # A value-taking option as the last argument is a usage error: rc=2 with
  # the option named on stderr. It used to be `shift 2` failing under set -e
  # — rc=1 and not one byte of output. The check runs before the jq guard,
  # so the contract holds on a runner without jq too.
  local opt
  for opt in -w --write -F --fleet-store -I --fleet-id -a --max-age; do
    test_start "fm_attest_missing_value${opt//-/_}"
    fm_run attest "$opt"
    fm_expect_rc 2
    test_start "fm_attest_missing_value${opt//-/_}_names_the_option"
    fm_expect_err "option '$opt' requires a value"
  done
}

test_fm_attest_write() {
  # --write takes a path; the bare `dot attest -w` case is pinned by
  # test_fm_attest_missing_value.
  local out="$FM_SANDBOX/work/attest-write.json"
  test_start "fm_attest_write"
  fm_run attest -w "$out"
  fm_expect_attest_rc
  test_start "fm_attest_write_reports_the_path"
  fm_expect_out "$out"
  test_start "fm_attest_write_lands_at_the_path"
  fm_expect_file "$out"
  test_start "fm_attest_write_is_a_json_document"
  if [[ "$(head -c 1 "$out" 2>/dev/null)" == "{" ]]; then
    fm_pass "starts a JSON object"
  else
    fm_fail "$out does not start a JSON object"
  fi
  test_start "fm_attest_write_no_breakage"
  fm_expect_no_forbidden
}

test_fm_attest_fleet_store() {
  local store="$FM_SANDBOX/work/fleetstore"
  test_start "fm_attest_fleet_store"
  fm_run attest -F "$store" -I fmnode
  fm_expect_attest_rc
  test_start "fm_attest_fleet_store_reports_the_store"
  fm_expect_out "$store/fmnode/"
  test_start "fm_attest_fleet_store_writes_under_the_id"
  fm_expect_file "$store/fmnode"
  test_start "fm_attest_fleet_store_writes_the_attestation"
  fm_expect_file_under "$store/fmnode" "workstation-attestation.json"
}

test_fm_attestation_is_an_alias_of_attest() {
  test_start "fm_attestation"
  fm_run attest
  fm_expect_attest_rc
  test_start "fm_attestation_is_alias_of_attest"
  fm_expect_out "--- Workstation Attestation ---"
  test_start "fm_attestation_reports_version"
  fm_expect_out_matches 'Version +[0-9]+\.[0-9]+\.[0-9]+'
}

# ── rollback ───────────────────────────────────────────────────────────────

test_fm_rollback_status() {
  test_start "fm_rollback_status"
  fm_run doctor rollback status
  fm_expect_rc 0
  test_start "fm_rollback_status_reports"
  fm_expect_out "== Dotfiles Rollback Status =="
  test_start "fm_rollback_status_reports_chezmoi"
  fm_expect_out "Chezmoi:"
  test_start "fm_rollback_status_lists_backups"
  fm_expect_out "== Available Backups =="
}

test_fm_rollback_backup() {
  test_start "fm_rollback_backup"
  fm_run doctor rollback backup
  fm_expect_rc 0
  test_start "fm_rollback_backup_creates_a_backup"
  fm_expect_out_matches 'Backup created: .*/backup_[0-9]{8}_[0-9]{6}_manual'
  test_start "fm_rollback_backup_lands_under_xdg_data_home"
  if find "$XDG_DATA_HOME/dotfiles/backups" -maxdepth 1 -type d -name 'backup_*_manual' 2>/dev/null | grep -q .; then
    fm_pass "backup directory written"
  else
    fm_fail "no backup_*_manual under $XDG_DATA_HOME/dotfiles/backups"
  fi
}

test_fm_rollback_clean() {
  test_start "fm_rollback_clean"
  fm_run doctor rollback clean
  fm_expect_rc 0
  test_start "fm_rollback_clean_reports"
  fm_expect_out_matches 'Cleaning old backups \(keeping last [0-9]+\)'
  test_start "fm_rollback_clean_completes"
  fm_expect_out "Cleanup complete"
}

test_fm_rollback_unknown() {
  test_start "fm_rollback_unknown"
  fm_run doctor rollback zzz-not-a-subcommand
  fm_expect_rc 1
  test_start "fm_rollback_unknown_prints_usage"
  fm_expect_any "Unknown command" "Usage"
}

# Content of <file> inside the Nth newest backup (1-based), as rollback-to
# numbers them.
fm_backup_content() {
  local n="$1" file="$2" dir
  dir="$(find "$XDG_DATA_HOME/dotfiles/backups" -maxdepth 1 -type d -name 'backup_*' | sort -r | sed -n "${n}p")"
  cat "$dir/$file" 2>/dev/null
}

test_fm_rollback_restore_paths() {
  # `rollback rollback` / `rollback-to N` / `restore FILE` rewrite $HOME from
  # a backup. $HOME is the sandbox here, so the real paths run for real.
  printf 'v1\n' >"$HOME/.bashrc"
  fm_run doctor rollback backup
  test_start "fm_rollback_restore_paths_backup"
  fm_expect_rc 0

  printf 'v2\n' >"$HOME/.bashrc"
  test_start "fm_rollback_rollback_force"
  fm_run doctor rollback rollback --force
  fm_expect_rc 0
  test_start "fm_rollback_rollback_restores_backup"
  if [[ "$(cat "$HOME/.bashrc")" == "v1" ]]; then fm_pass "restored v1"; else fm_fail "got $(cat "$HOME/.bashrc")"; fi

  printf 'v3\n' >"$HOME/.bashrc"
  local want
  want="$(fm_backup_content 1 .bashrc)"
  test_start "fm_rollback_rollback_to_index"
  fm_run doctor rollback rollback-to 1 --force
  fm_expect_rc 0
  test_start "fm_rollback_rollback_to_restores_that_backup"
  if [[ -n "$want" && "$(cat "$HOME/.bashrc")" == "$want" ]]; then fm_pass "restored backup #1"; else fm_fail "got $(cat "$HOME/.bashrc"), want $want"; fi

  printf 'v4\n' >"$HOME/.bashrc"
  want="$(fm_backup_content 1 .bashrc)"
  test_start "fm_rollback_restore_file"
  fm_run doctor rollback restore .bashrc
  fm_expect_rc 0
  test_start "fm_rollback_restore_file_content"
  if [[ "$(cat "$HOME/.bashrc")" == "$want" ]]; then fm_pass "file restored"; else fm_fail "got $(cat "$HOME/.bashrc"), want $want"; fi

  test_start "fm_rollback_restore_rejects_traversal"
  fm_run doctor rollback restore ../../etc/passwd
  fm_expect_rc 1
}

test_fm_rollback_git_reset_keeps_work() {
  # git-reset works on the source chezmoi names and on nothing else: not on
  # $HOME/.dotfiles, $CHEZMOI_SOURCE_DIR or the checkout dot runs from.
  local home="$FM_SANDBOX/rb-git-home" repo head own
  own="$(git -C "$FM_SANDBOX/.dotfiles" rev-parse HEAD)"
  repo="$home/.dotfiles"
  rm -rf "$home"
  mkdir -p "$repo"
  (
    cd "$repo" || exit 1
    git init -q -b main
    git config user.email fm@example.invalid
    git config user.name fm
    git config commit.gpgsign false
    git config tag.gpgsign false
    echo base >tracked.txt
    git add tracked.txt
    git commit -qm base
    git tag v1
    echo local >>tracked.txt
    git commit -qam local
    echo dirty >untracked.txt
  )
  head="$(git -C "$repo" rev-parse HEAD)"
  test_start "fm_rollback_git_reset_without_a_source"
  HOME="$home" fm_run doctor rollback git-reset --force
  fm_expect_rc 1
  test_start "fm_rollback_git_reset_touches_no_other_checkout"
  if [[ "$(git -C "$repo" rev-parse HEAD)" == "$head" && "$(git -C "$FM_SANDBOX/.dotfiles" rev-parse HEAD)" == "$own" ]] &&
    [[ -z "$(git -C "$repo" stash list)$(git -C "$FM_SANDBOX/.dotfiles" stash list)" ]]; then fm_pass; else fm_fail "a checkout chezmoi does not use was changed"; fi
  fm_chezmoi_source "$repo"
  test_start "fm_rollback_git_reset_force"
  HOME="$home" fm_run doctor rollback git-reset --force
  fm_expect_rc 0
  fm_stub chezmoi 'exit 0'
  test_start "fm_rollback_git_reset_resets_to_tag"
  if [[ "$(git -C "$repo" rev-parse HEAD)" == "$(git -C "$repo" rev-parse 'v1^{commit}')" ]]; then fm_pass "HEAD at v1"; else fm_fail "HEAD not at v1"; fi
  test_start "fm_rollback_git_reset_keeps_old_head"
  if [[ "$(git -C "$repo" for-each-ref --format='%(objectname)' 'refs/heads/rollback-backup/*')" == "$head" ]]; then fm_pass "old HEAD kept on rollback-backup/*"; else fm_fail "no rollback-backup branch at the old HEAD"; fi
  test_start "fm_rollback_git_reset_stashes_untracked"
  if git -C "$repo" show --name-only --format= 'stash@{0}^3' 2>/dev/null | grep -qx untracked.txt; then fm_pass "untracked file stashed"; else fm_fail "untracked file not in the stash"; fi
}

# ── drift ──────────────────────────────────────────────────────────────────

test_fm_drift_renders_the_dashboard() {
  test_start "fm_drift"
  fm_run doctor drift show
  # The chezmoi shim reports no status and no source path, and the orphan
  # list lives under the sandboxed XDG_STATE_HOME, so every drift class is
  # empty and the dashboard exits 0.
  fm_expect_rc 0
  test_start "fm_drift_renders_dashboard"
  fm_expect_out "--- Dotfiles Drift Dashboard ---"
  test_start "fm_drift_finds_nothing_in_the_sandbox"
  fm_expect_out "no drift detected"
}

test_fm_drift_json() {
  test_start "fm_drift_json"
  fm_run doctor drift show --json
  fm_expect_rc 0
  test_start "fm_drift_json_is_json"
  fm_expect_json
  test_start "fm_drift_json_has_total"
  fm_expect_out '"total"'
  test_start "fm_drift_json_total_is_zero"
  fm_expect_out_matches '"total": *0[^0-9]*$'
}

# ── history ────────────────────────────────────────────────────────────────

test_fm_history_counts_the_commands() {
  printf ': 1700000000:0;ls\n: 1700000001:0;git status\n: 1700000002:0;ls\n' \
    >"$FM_SANDBOX/.zsh_history"
  test_start "fm_history"
  fm_run shell history list
  fm_expect_rc 0
  test_start "fm_history_renders_analysis"
  fm_expect_out "--- History Analysis ---"
  test_start "fm_history_counts_commands"
  fm_expect_out_matches '^ +2 +ls$'
  test_start "fm_history_counts_by_base_command"
  fm_expect_out_matches '^ +1 +git$'
}

test_fm_history_missing() {
  local hist="$FM_SANDBOX/.zsh_history"
  local saved="$FM_SANDBOX/.zsh_history.saved"
  [[ -f "$hist" ]] && mv "$hist" "$saved"
  test_start "fm_history_missing"
  HISTFILE="$FM_SANDBOX/definitely-no-history" fm_run shell history list
  fm_expect_rc 0
  test_start "fm_history_missing_says_so"
  fm_expect_out "none yet"
  [[ -f "$saved" ]] && mv "$saved" "$hist"
  return 0
}

test_fm_env_histfile() {
  # HISTFILE, not a hardcoded ~/.zsh_history, selects what gets analysed.
  # ~/.zsh_history still holds the `ls` rows from test_fm_history_counts_the_commands, so the
  # named file is only honoured if `ls` is absent from the analysis.
  local alt="$FM_SANDBOX/work/alt_history"
  printf ': 1700000000:0;kubectl\n: 1700000001:0;kubectl\n' >"$alt"
  test_start "fm_env_histfile"
  HISTFILE="$alt" fm_run shell history list
  fm_expect_rc 0
  test_start "fm_env_histfile_analyses_the_named_file"
  fm_expect_out_matches '^ +2 +kubectl$'
  test_start "fm_env_histfile_ignores_the_default_file"
  if printf '%s\n' "$FM_OUT" | grep -Eq '^ +[0-9]+ +ls$'; then
    fm_fail "analysed ~/.zsh_history instead of \$HISTFILE"
  else
    fm_pass "no rows from ~/.zsh_history"
  fi
}

# ── benchmark / load-bench ─────────────────────────────────────────────────

test_fm_benchmark_times_a_shell() {
  test_start "fm_benchmark"
  fm_run doctor perf measure
  # benchmark.sh times `zsh -i -c exit` (through hyperfine when installed,
  # otherwise with its own loop). Without zsh there is nothing to time, so
  # the row skips — zsh is absent from the Linux CI runner.
  if ! command -v zsh >/dev/null 2>&1; then
    test_skip "zsh is not installed"
  else
    fm_expect_rc 0
  fi
  test_start "fm_benchmark_reports"
  fm_expect_out "--- Shell Performance Benchmark ---"
  test_start "fm_benchmark_reports_timings"
  if ! command -v zsh >/dev/null 2>&1; then
    test_skip "zsh is not installed"
  else
    # hyperfine present: "Mean: Nms". Absent (the macOS runners): the basic
    # loop prints "Average startup time: Nms" in plain mode and
    # "Average startup time   Nms" through ui_ok.
    fm_expect_out_matches 'Mean: +[0-9]+ms|Average startup time:? +[0-9]+ms'
  fi
}

test_fm_load_bench() {
  # Runs from the source tree: nothing is deployed in the sandbox.
  test_start "fm_load_bench"
  fm_run doctor perf --ready
  # It times an interactive zsh, which the Linux CI runner does not have.
  # Without one it says so and exits 1.
  if ! command -v zsh >/dev/null 2>&1; then
    fm_expect_rc 1
    test_start "fm_load_bench_names_the_missing_zsh"
    fm_expect_err "zsh is not installed"
    return 0
  fi
  fm_expect_rc 0
  test_start "fm_load_bench_reports_header"
  fm_expect_out "dot load benchmark (runs=5)"
  test_start "fm_load_bench_reports_timings"
  fm_expect_out_matches '^avg: [0-9]+(\.[0-9]+)? ms$'
}

test_fm_smoke_load_bench_pty() {
  # Needs the chezmoi-rendered .tmpl helper and a real pseudo-terminal.
  test_start "fm_smoke_load_bench_pty_is_routed"
  fm_run doctor perf --ready --pty
  # Without the rendered helper this exits non-zero; what matters is that the
  # dispatcher routes it rather than reporting an unknown command.
  if [[ "$FM_OUT$FM_ERR" == *"Unknown command"* ]]; then
    fm_fail "load-bench-pty is not routed by the dispatcher"
  else
    fm_pass "routed (rc=$FM_RC)"
  fi
}

# ── chaos / teleport / bundle ──────────────────────────────────────────────

test_fm_chaos_refuses_without_force() {
  # Without --force chaos must refuse: it deletes real config files.
  test_start "fm_chaos"
  fm_run_route diagnostics chaos --dry-run
  fm_expect_rc 1
  test_start "fm_chaos_refuses_without_force"
  # An error is a diagnostic: stderr only (ADR-020 N14, ui_err since v0.2.548).
  fm_expect_stderr "WARNING"
  test_start "fm_chaos_names_the_force_flag"
  fm_expect_out "--force"
  test_start "fm_chaos_left_the_sandbox_intact"
  if [[ -f "$FM_SANDBOX/.dotfiles/bin/dot" ]]; then
    fm_pass "sandbox untouched"
  else
    fm_fail "chaos removed sandbox state without --force"
  fi
}

test_fm_teleport_usage() {
  # `dot fleet push` with no user@host pushes to the fleet, so teleport's
  # own usage is reached directly, through the script it runs.
  test_start "fm_teleport_usage"
  fm_run_bin "$(dirname "$FM_DOT")/../plugins/fleet/libexec/teleport.sh"
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_teleport_usage_message"
  fm_expect_stderr "Usage: dot fleet push user@host"
}

test_fm_smoke_teleport() {
  fm_smoke teleport
}

test_fm_smoke_bundle() {
  # Archives ~/.dotfiles plus tool caches with zstd: hundreds of MB.
  fm_smoke bundle
}

# ── secret-audit / metrics / smoke-test / intelligence ─────────────────────

test_fm_secret_audit() {
  test_start "fm_secret_audit"
  fm_run secret check
  # secret-governance.sh scans the checkout's git index, which the sandbox
  # does not stage into. It exits 1 only when a staged file matches a
  # plaintext-secret pattern — a real finding to act on, not host variance.
  fm_expect_rc 0
  test_start "fm_secret_audit_reports"
  # "Secret governance: no staged files." with a clean index, "Secret
  # governance passed." with staged changes: match the prefix both share,
  # so the result does not depend on the contributor's index.
  fm_expect_out "Secret governance"
}

test_fm_metrics_shows_recorded_events() {
  # Seed a domain log with a log.v1 metric event, which the reader tails.
  mkdir -p "$XDG_STATE_HOME/dot/doctor"
  printf '%s\n' '{"schema":"cli/log.v1","time":"2026-01-01T00:00:00Z","level":"info","domain":"doctor","event":"metric","data":{"name":"fm_demo","value":"1","unit":"count"}}' \
    >"$XDG_STATE_HOME/dot/doctor/log.jsonl"
  test_start "fm_metrics"
  fm_run doctor metric list
  fm_expect_rc 0
  test_start "fm_metrics_shows_recorded_events"
  fm_expect_out "fm_demo"
  test_start "fm_metrics_count_argument"
  fm_run doctor metric list 5
  fm_expect_rc 0
}

test_fm_metrics_empty() {
  rm -f "$XDG_STATE_HOME/dot/doctor/log.jsonl"
  test_start "fm_metrics_empty"
  fm_run doctor metric list
  fm_expect_rc 0
  test_start "fm_metrics_empty_says_so"
  fm_expect_any "No metrics" "log.jsonl"
}

test_fm_smoke_test() {
  test_start "fm_smoke_test"
  fm_run_route diagnostics smoke-test
  # Deterministic in the sandbox: the chezmoi shim prints nothing for
  # --version, so smoke-test.sh must flag it as "output mismatch" and exit
  # 1. That is the property worth pinning — the smoke test checks what a
  # tool says, not merely that it resolves.
  fm_expect_rc 1
  test_start "fm_smoke_test_reports"
  fm_expect_out "--- Dotfiles Smoke Tests ---"
  test_start "fm_smoke_test_flags_the_silent_chezmoi_shim"
  fm_expect_out_matches 'chezmoi +output mismatch'
  test_start "fm_smoke_test_summarises_failures"
  fm_expect_out_matches '[0-9]+ failed +[0-9]+ passed'
}

test_fm_intelligence_renders_the_card() {
  test_start "fm_intelligence"
  fm_run top
  fm_expect_rc 0
  test_start "fm_intelligence_renders_surface"
  fm_expect_out "D O T F I L E S"
  test_start "fm_intelligence_names_the_platform"
  fm_expect_out_matches 'Platform.*@.* \((macOS|Linux|WSL) '
}

# ── restore ────────────────────────────────────────────────────────────────

fm_restore_git_fixture() {
  local repo="$FM_SANDBOX/work/restorerepo"
  [[ -d "$repo/.git" ]] && {
    printf '%s\n' "$repo"
    return 0
  }
  mkdir -p "$repo"
  git -C "$repo" init -q
  git -C "$repo" -c user.name=fm -c user.email=fm@example.com \
    commit -q --allow-empty -m "base"
  printf 'one\n' >"$repo/file.txt"
  git -C "$repo" add file.txt
  git -C "$repo" -c user.name=fm -c user.email=fm@example.com \
    commit -q -m "add file"
  printf '%s\n' "$repo"
}

test_fm_restore_list() {
  # Two writers share $XDG_DATA_HOME/dotfiles/backups: restore's own
  # create_backup names its directories backup-<stamp>, rollback.sh names
  # its backup_<stamp>_<reason>. --list must show both — it used to glob only
  # the first shape, so `dot doctor rollback backup` output was invisible to it.
  mkdir -p "$XDG_DATA_HOME/dotfiles/backups/backup-19990101_000000"
  test_start "fm_restore_list_rollback_backup"
  fm_run doctor rollback backup
  fm_expect_rc 0
  test_start "fm_restore_list"
  fm_run doctor restore --list
  fm_expect_rc 0
  test_start "fm_restore_list_reports"
  fm_expect_out "--- Available Backups ---"
  test_start "fm_restore_list_shows_rollback_backups"
  fm_expect_out_matches '^  backup_[0-9]{8}_[0-9]{6}_manual'
  test_start "fm_restore_list_shows_its_own_backups"
  fm_expect_out "  backup-19990101_000000"
  test_start "fm_restore_list_shows_git_history"
  fm_expect_out "--- Git History (last 10) ---"
}

test_fm_restore_list_no_commits() {
  # A checkout with no commits yet (a fresh `git init`) has no history to
  # show. `git log` exits 128 there, and --list used to exit with it after
  # printing the backups.
  local repo="$FM_SANDBOX/work/emptyrepo"
  mkdir -p "$repo"
  git -C "$repo" init -q
  test_start "fm_restore_list_no_commits"
  fm_chezmoi_source "$repo"
  fm_run doctor restore --list
  fm_expect_rc 0
  test_start "fm_restore_list_no_commits_says_so"
  fm_expect_out "no commits yet"
}

test_fm_restore_git_dry_run() {
  local repo
  repo="$(fm_restore_git_fixture)"
  test_start "fm_restore_git_dry_run"
  fm_chezmoi_source "$repo"
  fm_run doctor restore -n -g HEAD
  fm_expect_rc 0
  test_start "fm_restore_git_dry_run_makes_no_changes"
  fm_expect_any "Dry run" "dry run"
  test_start "fm_restore_git_dry_run_left_worktree_clean"
  if [[ -z "$(git -C "$repo" status --porcelain)" ]]; then
    fm_pass "worktree unchanged"
  else
    fm_fail "dry run modified the worktree"
  fi
}

test_fm_restore_diff() {
  local repo
  repo="$(fm_restore_git_fixture)"
  test_start "fm_restore_diff"
  fm_chezmoi_source "$repo"
  fm_run doctor restore -d HEAD~1
  fm_expect_rc 0
  test_start "fm_restore_diff_shows_the_diff"
  fm_expect_any "diff --git" "file.txt"
}

test_fm_restore_latest() {
  # --latest restores the newest backup that no rollback has gone past.
  printf 'fm-restore-v1\n' >"$HOME/.bashrc"
  fm_run doctor rollback backup
  test_start "fm_restore_latest_rollback_backup"
  fm_expect_rc 0
  printf 'fm-restore-v2\n' >"$HOME/.bashrc"
  test_start "fm_restore_latest"
  fm_run doctor restore --latest
  fm_expect_rc 0
  test_start "fm_restore_latest_restores_the_rollback_backup"
  fm_expect_out_matches 'Restoring from: backup_[0-9]{8}_[0-9]{6}_manual'
  test_start "fm_restore_latest_restores_the_file"
  if [[ "$(cat "$HOME/.bashrc")" == "fm-restore-v1" ]]; then
    fm_pass "restored fm-restore-v1"
  else
    fm_fail "got $(cat "$HOME/.bashrc"), want fm-restore-v1"
  fi
  test_start "fm_restore_latest_keeps_metadata_out_of_home"
  if [[ -e "$HOME/.backup_meta" ]]; then
    fm_fail "rollback's .backup_meta was restored into \$HOME"
  else
    fm_pass "no .backup_meta in \$HOME"
  fi
}

test_fm_restore_latest_none() {
  # With nothing to restore it must fail cleanly rather than restore
  # something arbitrary.
  test_start "fm_restore_latest_none"
  XDG_DATA_HOME="$FM_SANDBOX/work/no-backups-data" fm_run doctor restore --latest
  fm_expect_rc 1
  test_start "fm_restore_latest_none_handles_no_backups"
  # An error is a diagnostic: stderr only (ADR-020 N14, ui_err since v0.2.548).
  fm_expect_stderr "No backups found"
}

test_fm_restore_usage() {
  test_start "fm_restore_usage"
  fm_run doctor restore
  fm_expect_rc 0
  test_start "fm_restore_usage_prints_options"
  fm_expect_out "--latest"
  test_start "fm_restore_usage_rejects_unknown_option"
  fm_run doctor restore --zzz-not-an-option
  # A usage error exits 64 with the usage on stderr (dot_usage_error, v0.2.548).
  fm_expect_rc 64
  test_start "fm_restore_usage_unknown_message"
  fm_expect_stderr "unknown option '--zzz-not-an-option' for 'dot doctor restore'"
}

test_fm_env_dotfiles_dir() {
  # restore reads the checkout chezmoi names as its source, whatever
  # DOTFILES_DIR says: point that one elsewhere and require the source's commits.
  local repo
  repo="$(fm_restore_git_fixture)"
  mkdir -p "$XDG_DATA_HOME/dotfiles/backups"
  test_start "fm_env_dotfiles_dir"
  fm_chezmoi_source "$repo"
  DOTFILES_DIR="$FM_SANDBOX/.dotfiles" fm_run doctor restore --list
  fm_expect_rc 0
  test_start "fm_env_dotfiles_dir_does_not_move_restore"
  fm_expect_out_matches '^[0-9a-f]{7,} add file$'
  fm_stub chezmoi 'exit 0'
}

# ── run ────────────────────────────────────────────────────────────────────

echo ""
echo "── FEATURE-MATRIX: diagnostics (state, backup, history) ──"
echo ""

test_fm_snapshot_writes_a_snapshot
test_fm_snapshot_baseline
test_fm_env_xdg_state_home
test_fm_attest_reports_the_workstation
test_fm_attest_json
test_fm_attest_missing_value
test_fm_attest_write
test_fm_attest_fleet_store
test_fm_attestation_is_an_alias_of_attest
test_fm_rollback_status
test_fm_rollback_backup
test_fm_rollback_clean
test_fm_rollback_unknown
test_fm_rollback_restore_paths
test_fm_rollback_git_reset_keeps_work
test_fm_drift_renders_the_dashboard
test_fm_drift_json
test_fm_history_counts_the_commands
test_fm_history_missing
test_fm_env_histfile
test_fm_benchmark_times_a_shell
test_fm_load_bench
test_fm_smoke_load_bench_pty
test_fm_chaos_refuses_without_force
test_fm_teleport_usage
test_fm_smoke_teleport
test_fm_smoke_bundle
test_fm_secret_audit
test_fm_metrics_shows_recorded_events
test_fm_metrics_empty
test_fm_smoke_test
test_fm_intelligence_renders_the_card
test_fm_restore_list
test_fm_restore_list_no_commits
test_fm_restore_git_dry_run
test_fm_restore_diff
test_fm_restore_latest
test_fm_restore_latest_none
test_fm_restore_usage
test_fm_env_dotfiles_dir

fm_finish
