#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
#
# End-to-end flows for plugins/doctor/libexec/heal.sh: flag parsing, the
# concurrency lock (flock present / absent, lock held), the
# interactive confirmation, dry-run vs apply, and every summary line.
# Every dependency heal checks for is a PATH shim, `mise` is a shim
# (so nothing is downloaded), the lock lives in a sandbox
# XDG_RUNTIME_DIR, and HOME is the cov sandbox — nothing on the host
# is repaired.
#
# AUTO-GENERATED: false (hand-written)

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/terminal.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"

# Route child xtrace to the runner's trace stream even when a probe
# captures 2>&1. heal.sh itself does `exec 9>lockfile`, so fd 9 is
# NOT usable here — fd 19 keeps the trace intact past the lock.
exec 21>&2
export BASH_XTRACEFD=21

HEAL_FILE="$REPO_ROOT/plugins/doctor/libexec/heal.sh"
BASH_BIN="$(command -v bash)"

trap cov_teardown_sandbox EXIT
cov_setup_sandbox

# Substring refutation on an already-captured string. The framework's
# assert_output_not_contains re-runs its arguments through `eval`, so
# feeding captured output back in breaks on any shell metacharacter the
# program happened to print.
_refute_contains() { # <needle> <haystack> <msg>
  if [[ "$2" != *"$1"* ]]; then
    ((TESTS_PASSED++)) || true
    printf '%b\n' "  ${GREEN}✓${NC} $CURRENT_TEST: $3"
    return 0
  fi
  ((TESTS_FAILED++)) || true
  printf '%b\n' "  ${RED}✗${NC} $CURRENT_TEST: $3"
  printf '%b\n' "    Should not contain: '$1'"
  return 1
}

# Shim every tool heal_missing_dependencies probes so the dependency
# pass is deterministic (zero missing) regardless of the host.
_deps="$DOTFILES_COV_TMPDIR/deps"
mkdir -p "$_deps"
for _t in zsh chezmoi starship rg bat fzf zoxide atuin yazi zellij nu pueue pueued wasmtime sops age hyperfine mise direnv; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$_deps/$_t"
  chmod +x "$_deps/$_t"
done
# An apply writes the files that heal looks for afterwards.
cat >"$_deps/chezmoi" <<'STUB'
#!/usr/bin/env bash
[[ "${1:-}" != apply ]] || : | tee "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"
STUB
export PATH="$_deps:$PATH"

# Lock directory under the sandbox so parallel test files never share
# /tmp/dotfiles-heal.lock.
export XDG_RUNTIME_DIR="$DOTFILES_COV_TMPDIR/run"
mkdir -p "$XDG_RUNTIME_DIR"
_lock_link="$XDG_RUNTIME_DIR/dotfiles-heal.lock.pid"

_heal() { # [args]  (stdin passes through)
  "$BASH_BIN" "$HEAL_FILE" "$@" 2>&1
}

_healthy_home() { # make HOME pass every heal check
  touch "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"
  mkdir -p "$HOME/.config/shell" "$HOME/.config/nvim" "$HOME/.config/git"
}

_unhealthy_home() { # remove the critical files heal looks for
  rm -f "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.profile"
  rm -rf "$HOME/.config/shell" "$HOME/.config/nvim" "$HOME/.config/git"
}

test_start "help_prints_usage_and_exits_0"
_out="$(_heal --help)"
_rc=$?
assert_equals 0 "$_rc" "--help exits 0"
assert_contains "Dotfiles Heal - Auto-repair common issues" "$_out" "usage banner printed"

test_start "unknown_option_prints_usage_and_exits_1"
_out="$(_heal --bogus)"
_rc=$?
assert_equals 1 "$_rc" "unknown option exits 1"
assert_contains "Unknown option: --bogus" "$_out" "option named"
assert_contains "Usage:" "$_out" "usage printed after error"

test_start "dry_run_counts_issues_without_fixing"
_unhealthy_home
_out="$(_heal --dry-run)"
_rc=$?
assert_equals 0 "$_rc" "dry-run exits 0"
assert_contains "Dry-run mode (no changes will be made)" "$_out" "dry-run announced"
assert_contains "issue(s). Run without --dry-run to apply fixes." "$_out" "issue count summarised"
assert_file_not_exists "$HOME/.config/nvim" "dry-run created nothing"

test_start "dry_run_healthy_home_reports_healthy"
_healthy_home
_out="$(_heal -n)"
_rc=$?
assert_equals 0 "$_rc" "dry-run exits 0"
assert_contains "Healthy." "$_out" "healthy summary printed"

test_start "force_apply_fixes_issues_and_logs_completion"
_unhealthy_home
rm -f "$XDG_STATE_HOME/dot/doctor/heal.log"
_out="$(_heal --force)"
_rc=$?
assert_equals 0 "$_rc" "forced heal exits 0"
assert_contains "Done!" "$_out" "done summary printed"
assert_contains "fix(es) for" "$_out" "fix count summarised"
assert_dir_exists "$HOME/.config/nvim" "missing xdg dir was created"
assert_contains "HEAL_COMPLETE:" "$(cat "$XDG_STATE_HOME/dot/doctor/heal.log")" "completion persisted"

test_start "interactive_decline_aborts"
_healthy_home
_out="$(at_terminal n "$BASH_BIN" "$HEAL_FILE")"
_rc=$?
assert_equals 0 "$_rc" "declined heal exits 0"
assert_contains "This will auto-repair" "$_out" "confirmation shown"
assert_contains "nothing was changed" "$_out" "abort acknowledged"

test_start "nobody_to_ask_repairs_nothing_and_fails"
_unhealthy_home
_rc=0
_out="$(env -u DOTFILES_NONINTERACTIVE "$BASH_BIN" "$HEAL_FILE" </dev/null 2>&1)" || _rc=$?
assert_equals 1 "$_rc" "a script can tell that nothing was repaired"
assert_contains "add --force" "$_out" "and is told how"
assert_file_not_exists "$HOME/.config/nvim" "nothing was created"

test_start "interactive_accept_on_healthy_home_reports_healthy"
_healthy_home
_out="$(at_terminal y "$BASH_BIN" "$HEAL_FILE")"
_rc=$?
assert_equals 0 "$_rc" "accepted heal exits 0"
assert_contains "Healthy." "$_out" "healthy summary printed after apply pass"

test_start "issues_without_possible_fix_points_at_doctor"
_healthy_home
mkdir -p "$HOME/ro"
ln -s /nonexistent/target "$HOME/ro/dead"
chmod 555 "$HOME/ro"
_out="$(DOTFILES_NONINTERACTIVE=1 _heal)"
_rc=$?
chmod 755 "$HOME/ro"
rm -rf "$HOME/ro"
assert_equals 1 "$_rc" "a repair that failed exits 1"
assert_contains "1 repair(s) failed" "$_out" "the failed repair is counted"
assert_contains "but no fixes could be applied" "$_out" "no-fix summary printed"
assert_contains "dot doctor" "$_out" "doctor hint printed"

test_start "failed_chezmoi_apply_exits_nonzero"
_unhealthy_home
_failing="$DOTFILES_COV_TMPDIR/failing-chezmoi"
mkdir -p "$_failing"
cat >"$_failing/chezmoi" <<'STUB'
#!/usr/bin/env bash
# `chezmoi status` reports no drift; every apply fails.
[[ "${1:-}" == status ]] && exit 0
exit 1
STUB
chmod +x "$_failing/chezmoi"
_out="$(PATH="$_failing:$PATH" _heal --force)"
_rc=$?
assert_equals 1 "$_rc" "a shell-config apply that failed exits 1"
assert_contains "repair(s) failed" "$_out" "the failure is reported"
_healthy_home

test_start "flock_available_takes_the_lock_and_runs"
_flock="$DOTFILES_COV_TMPDIR/flock-ok"
mkdir -p "$_flock"
printf '#!/usr/bin/env bash\nexit 0\n' >"$_flock/flock"
chmod +x "$_flock/flock"
_healthy_home
_out="$(PATH="$_flock:$PATH" _heal -n)"
_rc=$?
assert_equals 0 "$_rc" "flock path exits 0"
assert_contains "Healthy." "$_out" "run proceeds after flock"
assert_file_exists "$XDG_RUNTIME_DIR/dotfiles-heal.lock" "lock file opened in XDG_RUNTIME_DIR"

test_start "flock_contended_and_link_held_reports_already_running"
_flockno="$DOTFILES_COV_TMPDIR/flock-no"
mkdir -p "$_flockno"
printf '#!/usr/bin/env bash\nexit 1\n' >"$_flockno/flock"
chmod +x "$_flockno/flock"
ln -s "$$" "$_lock_link"
_out="$(PATH="$_flockno:$PATH" _heal -n)"
_rc=$?
assert_equals 75 "$_rc" "contended lock exits 75"
assert_contains "Already running" "$_out" "already-running warning printed"
_refute_contains "Dotfiles Heal" "$_out" "the banner is suppressed"
rm "$_lock_link"

test_start "without_flock_a_held_link_reports_already_running"
_noflock="$DOTFILES_COV_TMPDIR/noflock"
mkdir -p "$_noflock"
for _t in bash env dirname basename find readlink date mkdir rmdir rm ln cat sed awk grep head tail tr wc sort uname tput touch cp mv chmod stat printf; do
  _p="$(command -v "$_t" 2>/dev/null || true)"
  [[ -n "$_p" ]] && ln -sf "$_p" "$_noflock/$_t"
done
ln -s "$$" "$_lock_link"
_out="$(PATH="$_deps:$_noflock" _heal -n)"
_rc=$?
assert_equals 75 "$_rc" "a held link exits 75"
assert_contains "Already running" "$_out" "already-running warning printed"
assert_equals "$$" "$(readlink "$_lock_link")" "and the holder keeps its lock"

test_start "without_flock_a_killed_run_does_not_block_the_next"
sleep 0 &
_dead=$!
wait "$_dead"
ln -sfn "$_dead" "$_lock_link"
_out="$(PATH="$_deps:$_noflock" _heal -n)"
_refute_contains "Already running" "$_out" "the lock of a process that is gone is taken over"
assert_false "[[ -L '$_lock_link' ]]" "and released at the end"

# _missing_age BREW_RC MISE_RC: run heal --force with age missing, brew
# (the package manager heal finds first) exiting BREW_RC and `mise`
# exiting MISE_RC. Sets _out and _rc.
_missing_age() {
  local d="$DOTFILES_COV_TMPDIR/missing-age-$1-$2" t
  mkdir -p "$d"
  for t in "$_deps"/*; do
    [[ "${t##*/}" == age || "${t##*/}" == mise ]] || ln -sf "$t" "$d/${t##*/}"
  done
  printf '#!/usr/bin/env bash\nexit %s\n' "$1" >"$d/brew"
  printf '#!/usr/bin/env bash\nexit %s\n' "$2" >"$d/mise"
  chmod +x "$d/brew" "$d/mise"
  _healthy_home
  _out="$(PATH="$d:$_noflock" _heal --force)"
  _rc=$?
}

test_start "a_missing_tool_that_installs_is_a_fix"
_missing_age 0 0
assert_equals 0 "$_rc" "the install and mise install succeed: exits 0"
assert_contains "Installed 1 of 1 packages" "$_out" "the tool counts as installed"
_refute_contains "repair(s) failed" "$_out" "nothing is reported failed"

test_start "a_failed_install_and_mise_install_are_counted"
_missing_age 1 1
assert_equals 1 "$_rc" "a failed install exits 1"
assert_contains "Installed 0 of 1 packages" "$_out" "the tool is not counted as installed"
assert_contains "2 repair(s) failed" "$_out" "the install and mise install both count"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
