#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091
# chezmoi-apply.sh phase by phase: lock, run_step, snapshot, the AI
# provider offer, post-apply repair. Every run is sandboxed (HOME, XDG
# dirs, runtime dir) with stub chezmoi/mise/gum/curl/flock recording their
# calls; curl always fails, so no installer is ever downloaded.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/ai_pins.sh"
CODEX_PIN="$(ai_tool_pin codex)"
QWEN_PIN="$(ai_tool_pin npm:@qwen-code/qwen-code)"
source "$SCRIPT_DIR/../../framework/host_path.sh"

APPLY="$REPO_ROOT/scripts/ops/chezmoi-apply.sh"
REAL_BASH="$(command -v bash)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
# The pickers would block on a real terminal prompt, and the tools these
# cases stub as present or missing must not come from the host instead.
SYS="$(host_path_without "$WORK/sys" gum fzf dot-ui mise agy aider amp claude codex copilot crush cursor-agent gemini goose ollama opencode qwen sgpt)"
N=0

# stub <name> <body>: a command that logs "name args" to calls, then runs body.
stub() {
  {
    printf '#!%s\n' "$REAL_BASH"
    printf 'printf "%%s\\n" "%s $*" >>"%s/calls"\n' "$1" "$D"
    printf '%s\n' "$2"
  } >"$D/stubs/$1"
  chmod +x "$D/stubs/$1"
}

# new_case: a fresh sandbox with chezmoi, dot, mise, curl and a free flock.
new_case() {
  N=$((N + 1))
  D="$WORK/c$N"
  mkdir -p "$D/home/.config" "$D/home/.local/state" "$D/home/.cache" "$D/run" "$D/stubs"
  : >"$D/calls"
  stub chezmoi 'case "$1" in apply) [ -n "${STUB_OUT:-}" ] && echo "$STUB_OUT"; exit "${STUB_RC:-0}" ;; esac; exit 0'
  stub dot 'exit 0'
  stub curl 'exit 1'
  stub mise 'exit 0'
  stub flock 'exit 0'
}

# with_gum: gum spin runs its command; choose answers GUM_CHOICE (or, with
# --no-limit, the comma-separated GUM_PICK). choose reads its whole menu
# first, as real gum does: the script pipes the menu in under pipefail, so
# a stub that exits before the writer runs fails that pipeline with EPIPE
# and the script discards the answer.
with_gum() {
  stub gum '
case "$1" in
  spin) while [ "$#" -gt 0 ] && [ "$1" != "--" ]; do shift; done; shift; "$@"; exit $? ;;
  choose)
    cat >/dev/null
    case "$*" in
      *--no-limit*) printf "%s\n" "${GUM_PICK:-}" | tr "," "\n" ;;
      *) printf "%s\n" "${GUM_CHOICE:-Skip}" ;;
    esac ;;
esac
exit 0'
}

# env -i would drop the coverage run's tracer as well: pass it on.
COV_ENV=()
for v in BASH_ENV PS4 COV_TRACE_FILE COV_ROOT; do
  [[ -z "${!v:-}" ]] || COV_ENV+=("$v=${!v}")
done
_env() {
  env -i ${COV_ENV[@]+"${COV_ENV[@]}"} HOME="$D/home" XDG_CONFIG_HOME="$D/home/.config" XDG_STATE_HOME="$D/home/.local/state" \
    XDG_CACHE_HOME="$D/home/.cache" XDG_RUNTIME_DIR="$D/run" TMPDIR="$D/run" \
    PATH="$D/stubs:$SYS" TERM=dumb NO_COLOR=1 LANG=C.UTF-8 "$@"
}

# apply [VAR=value...]: run without a terminal; sets OUT and RC.
apply() {
  RC=0
  OUT="$(cd "$D" && _env "$@" "$REAL_BASH" "$APPLY" </dev/null 2>&1)" || RC=$?
}

# apply_tty [VAR=value...]: run on a pseudo-terminal (stdin and stdout are
# TTYs). stdin is held open until the run ends: util-linux script(1)
# hangs up the child once its stdin reaches EOF.
apply_tty() {
  local inner="$D/inner.sh" i=0
  {
    printf '#!%s\n' "$REAL_BASH"
    printf 'cd %q\n' "$D"
    printf 'env -i HOME=%q XDG_CONFIG_HOME=%q XDG_STATE_HOME=%q XDG_CACHE_HOME=%q XDG_RUNTIME_DIR=%q TMPDIR=%q PATH=%q TERM=dumb NO_COLOR=1 LANG=C.UTF-8' \
      "$D/home" "$D/home/.config" "$D/home/.local/state" "$D/home/.cache" "$D/run" "$D/run" "$D/stubs:$SYS"
    printf ' %q' ${COV_ENV[@]+"${COV_ENV[@]}"} "$@" "$REAL_BASH" "$APPLY"
    printf '\necho $? >%q\n' "$D/tty.rc"
  } >"$inner"
  chmod +x "$inner"
  {
    while [[ ! -f "$D/tty.rc" && $i -lt 600 ]]; do
      sleep 0.1
      i=$((i + 1))
    done
  } | if [[ "$(uname -s)" == Darwin ]]; then
    script -q "$D/tty.out" "$inner" >/dev/null 2>&1
  else
    script -qec "$inner" "$D/tty.out" >/dev/null 2>&1
  fi
  RC="$(cat "$D/tty.rc" 2>/dev/null || echo none)"
  OUT="$(tr -d '\r' <"$D/tty.out" 2>/dev/null)"
}

called() { grep -qF -- "$1" "$D/calls"; }
yes_no() { if "$@"; then echo yes; else echo no; fi; }
has() { [[ "$OUT" == *"$1"* ]]; }

# ── lock ──────────────────────────────────────────────────────────────
test_start "apply_lock_held_by_another_run_is_said"
new_case
stub flock 'exit 1'
apply
assert_equals "75:yes:no" "$RC:$(yes_no has 'Already running'):$(yes_no called 'chezmoi apply')" \
  "a busy lock warns, exits 75 and never applies"

test_start "apply_lock_free_applies"
new_case
apply
assert_equals "0:yes" "$RC:$(yes_no called 'chezmoi apply --force')" "a free lock applies with --force"

test_start "without_flock_a_running_apply_holds_the_lock"
new_case
rm "${D:?}/stubs/flock"
rm -f "${SYS:?}/flock" # as on macOS; the later cases stub it again
ln -s "$$" "$D/run/dotfiles-chezmoi-apply.lock.pid"
apply
assert_equals "75:yes:no" "$RC:$(yes_no has 'Already running'):$(yes_no called 'chezmoi apply')" "this one stands down"
assert_equals "$$" "$(readlink "$D/run/dotfiles-chezmoi-apply.lock.pid")" "and leaves the lock"
rm "$D/run/dotfiles-chezmoi-apply.lock.pid"
apply
assert_equals "0:yes" "$RC:$(yes_no called 'chezmoi apply --force')" "without it, the apply runs"
assert_equals "" "$(ls "$D/run")" "and releases its own"

# ── run_step ──────────────────────────────────────────────────────────
test_start "apply_failure_shows_the_captured_output_and_exits_1"
new_case
apply STUB_RC=2 STUB_OUT=boom
assert_equals "1:yes:no" "$RC:$(yes_no has boom):$(yes_no has Status)" \
  "a failed apply prints its output and stops before the status phase"

test_start "apply_output_is_hidden_unless_verbose"
new_case
apply STUB_OUT=applied-output
assert_equals "no" "$(yes_no has applied-output)" "quiet by default"

test_start "apply_output_is_shown_with_verbose"
new_case
apply STUB_OUT=applied-output DOTFILES_CHEZMOI_VERBOSE=1
assert_equals "yes" "$(yes_no has applied-output)" "DOTFILES_CHEZMOI_VERBOSE=1 shows it"

test_start "apply_verbose_with_no_output_prints_nothing_extra"
new_case
apply DOTFILES_CHEZMOI_VERBOSE=1
assert_equals "0" "$RC" "an empty capture is fine"

# ── snapshot and repair ───────────────────────────────────────────────
test_start "apply_takes_a_baseline_snapshot_on_first_run"
new_case
apply
assert_file_exists "$D/home/.local/state/dot/config/snapshots/baseline.json" "baseline written"

test_start "apply_snapshot_can_be_turned_off"
new_case
apply DOTFILES_SNAPSHOT_ON_APPLY=0
assert_file_not_exists "$D/home/.local/state/dot/config/snapshots/baseline.json" "no baseline"

test_start "apply_runs_post_apply_repair_by_default"
new_case
apply
assert_equals "yes" "$(yes_no has 'Post-apply checks')" "repair runs"

test_start "apply_post_apply_repair_can_be_turned_off"
new_case
apply DOTFILES_POST_APPLY_REPAIR=0
assert_equals "no" "$(yes_no has 'Post-apply checks')" "repair skipped"

# ── AI provider offer ─────────────────────────────────────────────────
test_start "apply_without_a_terminal_never_offers_installs"
new_case
with_gum
apply GUM_CHOICE="Install all"
assert_equals "0:no" "$RC:$(yes_no called 'gum choose')" "no TTY, no menu"

# The menu writer can lose the race to a stub that never reads it (seen
# on loaded CI runners); delaying the writer makes that order certain.
test_start "gum_stub_choose_waits_for_its_whole_menu"
new_case
with_gum
GUM_RC=0
GUM_ANSWER="$(
  trap '' PIPE
  {
    sleep 0.3
    printf '%s\n' a b c
  } | GUM_CHOICE=a "$D/stubs/gum" choose --header h
)" || GUM_RC=$?
assert_equals "0:a" "$GUM_RC:$GUM_ANSWER" "a late menu writer still gets its pipeline's answer back"

test_start "apply_help_applies_nothing"
new_case
RC=0
OUT="$(cd "$D" && _env "$REAL_BASH" "$APPLY" --help </dev/null 2>&1)" || RC=$?
assert_equals "0:yes:no" "$RC:$(yes_no has 'dot apply [OPTIONS] [-- CHEZMOI_ARGS]'):$(yes_no called 'chezmoi apply')" \
  "--help prints the usage and exits"

test_start "apply_strict_aliases_are_checked_before_chezmoi_runs"
new_case
cat >"$D/stubs/bash" <<EOF
#!$REAL_BASH
case "\$1" in
  */shell/libexec/alias-governance.sh) echo "governance policy=\$DOTFILES_ALIAS_POLICY" >>"$D/calls"; exit "\${GOVERNANCE_RC:-0}" ;;
esac
exec "$REAL_BASH" "\$@"
EOF
chmod +x "$D/stubs/bash"
apply DOTFILES_ALIAS_STRICT_MODE=1
assert_equals "0:yes" "$RC:$(yes_no called 'governance policy=strict')" "strict mode runs the check"
apply DOTFILES_ALIAS_STRICT_MODE=1 GOVERNANCE_RC=1
assert_equals "1" "$RC" "a policy violation ends the apply"
assert_equals "1" "$(grep -c '^chezmoi apply --force' "$D/calls")" "before chezmoi runs a second time"
apply
assert_equals "2" "$(grep -c '^governance' "$D/calls")" "without strict mode there is no check"

if command -v script >/dev/null 2>&1; then
  test_start "apply_tty_failure_under_gum_exits_1"
  new_case
  with_gum
  apply_tty TERM=xterm STUB_RC=2 STUB_OUT=boom # no spinner on a dumb terminal
  assert_equals "1:yes:yes:yes" "$RC:$(yes_no has boom):$(yes_no has '✗'):$(yes_no called 'gum spin')" \
    "the spinner path reports the failed step and stops"

  test_start "apply_tty_install_all_installs_every_missing_provider"
  new_case
  with_gum
  apply_tty GUM_CHOICE="Install all"
  assert_equals "0:yes:yes:yes" \
    "$RC:$(yes_no called 'gum choose --header'):$(yes_no called "mise use -g codex@$CODEX_PIN"):$(yes_no called "mise use -g npm:@qwen-code/qwen-code@$QWEN_PIN")" \
    "mise installs each one, and the run completes"

  test_start "apply_tty_install_all_tries_native_installers"
  assert_equals "yes:yes" "$(yes_no called 'curl'):$(yes_no has 'Shell reload')" \
    "claude's native installer is tried (curl), then the run carries on"

  test_start "apply_tty_choose_installs_only_the_picked_providers"
  new_case
  with_gum
  apply_tty GUM_CHOICE="Choose which to install" GUM_PICK="Codex CLI,,Qwen Code"
  assert_equals "0:yes:yes:no" \
    "$RC:$(yes_no called "mise use -g codex@$CODEX_PIN"):$(yes_no called "mise use -g npm:@qwen-code/qwen-code@$QWEN_PIN"):$(yes_no called 'npm:@github/copilot')" \
    "codex and qwen, not copilot; blank picks are ignored"

  test_start "apply_tty_skip_installs_nothing"
  new_case
  with_gum
  apply_tty GUM_CHOICE=Skip
  assert_equals "0:yes:no" "$RC:$(yes_no called 'gum choose --header'):$(yes_no called 'mise use')" "skip means skip"

  test_start "apply_tty_noninteractive_never_offers_installs"
  new_case
  with_gum
  apply_tty DOTFILES_NONINTERACTIVE=1 GUM_CHOICE="Install all"
  assert_equals "0:no" "$RC:$(yes_no called 'gum choose')" "DOTFILES_NONINTERACTIVE=1 suppresses the menu"

  test_start "apply_tty_ci_never_offers_installs"
  new_case
  with_gum
  apply_tty CI=1 GUM_CHOICE="Install all"
  assert_equals "0:no" "$RC:$(yes_no called 'gum choose')" "CI suppresses the menu"

  test_start "apply_tty_without_mise_explains_and_carries_on"
  new_case
  with_gum
  rm -f "$D/stubs/mise"
  apply_tty GUM_CHOICE="Install all"
  assert_equals "0:yes:no:yes" \
    "$RC:$(yes_no has 'install mise first'):$(yes_no called 'gum choose'):$(yes_no has 'Shell reload')" \
    "no mise: a hint, no menu, and the run completes"
else
  test_skip "script(1) is not installed"
fi

# The logs are kept as long as PRIVACY.md says on every machine, not only on
# one with the maintenance job, which nothing sets up by default.
test_start "an_apply_drops_old_logs_once_a_day"
new_case
bypass="$D/home/.local/state/dot/security/audit-bypass.log"
mkdir -p "${bypass%/*}"
old_and_apply() {
  printf '2020-01-01T00:00:00Z\tbranch=b\n' >"$bypass"
  apply
}
old_and_apply
assert_equals "0|" "$RC|$(cat "$bypass")" "the first apply of the day drops them"
old_and_apply
assert_equals "0|1" "$RC|$(grep -c . "$bypass")" "the next one does not look again"
touch -t 202001010000 "$D/home/.local/state/dot/system/log-retention"
old_and_apply
assert_equals "0|" "$RC|$(cat "$bypass")" "a day later, one does"

# The lock ends with the apply that took it, not with a program the apply left
# running: every later `dot sync` would stand down and change nothing.
test_start "a_program_left_running_does_not_hold_the_lock"
new_case
# A bash before 4 keeps its copy of the lock open in what it starts. No system
# has both: a Mac has no flock(1).
if real_flock="$(command -v flock)" && ((BASH_VERSINFO[0] > 3)); then
  ln -sf "$real_flock" "$D/stubs/flock"
  stub chezmoi '[ "$1" != apply ] || { sleep 60 >/dev/null 2>&1 & echo $! >"${0%/*}/../left"; }'
  apply
  first="$(cat "$D/left" 2>/dev/null)"
  apply
  assert_equals "0:no:2" "$RC:$(yes_no has 'Already running'):$(grep -c '^chezmoi apply' "$D/calls")" \
    "the next apply runs"
  kill "$first" "$(cat "$D/left")" 2>/dev/null || true
else
  echo "  no flock(1) here, or an old bash: the lock is a link that names the process"
fi

print_summary
