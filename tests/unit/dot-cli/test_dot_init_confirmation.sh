#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The trust prompt and end-of-options handling in cmd_init.
#
# `dot config init` clones a stranger's repository and runs its scripts, so it asks
# for confirmation first — but only when stdin is a terminal. Under any test
# harness it is not, so neither the prompt nor the abort had ever run. Both
# are driven here through script(1), which gives the command a real pty.
#
# Nothing is cloned: chezmoi is a stub and CHEZMOI_SOURCE_DIR points into a
# temporary directory this suite owns.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

INIT_MODULE="$REPO_ROOT/plugins/config/libexec/init.sh"

WORK="$(mktemp -d -t dotinit.XXXXXX)"
cov_setup_sandbox
trap 'rm -rf "$WORK"; cov_teardown_sandbox' EXIT

mkdir -p "$WORK/stubs" "$WORK/src"
dot_fixture_basebin "$WORK/base"
# chezmoi_stand_in: a chezmoi that says and notes what it is asked. With
# nothing to apply its status is empty, as the real one's is.
chezmoi_stand_in() {
  printf '#!/bin/sh\necho "chezmoi $*" >>"%s"\ncase " $* " in *" status "*) ;; *) echo "chezmoi $*" ;; esac\n' \
    "$WORK/chezmoi-calls.log" >"$WORK/stubs/chezmoi"
  chmod +x "$WORK/stubs/chezmoi"
}
chezmoi_stand_in

# ── 0. The old source folder under a name of its own ───────────────────────

test_start "each_replaced_source_keeps_its_place_and_gets_a_new_name"
mkdir -p "$WORK/a_b"
aside_names() (
  source "$INIT_MODULE"
  date() { echo 20260101-000000; }
  for text in one two three; do
    mkdir "$WORK/a_b/source" && echo "$text" >"$WORK/a_b/source/f"
    _init_aside "$WORK/a_b/source"
  done
)
taken="$WORK/a_b/source.bak.20260101-000000"
assert_equals "$taken $taken""_1 $taken""_2" "$(aside_names | paste -sd ' ' -)" "three in one second, in a folder with an underscore"
assert_equals "one two three" "$(cat "$taken/f" "$taken"_1/f "$taken"_2/f | paste -sd ' ' -)" "and each is whole"

# ── 1. End-of-options marker ───────────────────────────────────────────────
#
# Driven in-process: no terminal is needed for the option parser, and the
# module is sourced from its real path so the run is attributed to it.
(
  export CHEZMOI_SOURCE_DIR="$WORK/not-yet-cloned"
  export XDG_STATE_HOME="$WORK/endopts-state" # its lock names this process
  export PATH="$WORK/stubs:$WORK/base"
  export DOTFILES_NONINTERACTIVE=1
  source "$INIT_MODULE"
  cmd_init alice --yes --
) >"$WORK/endopts.out" 2>&1
IN_RC=$?

test_start "init_stops_parsing_at_a_double_dash"
assert_equals "0" "$IN_RC" "a trailing -- should be accepted, not rejected"
assert_contains "github.com/alice/dotfiles.git" "$(cat "$WORK/endopts.out")" \
  "the user argument before -- should still be resolved"
OUT="$(CHEZMOI_SOURCE_DIR="$WORK/not-yet-cloned" PATH="$WORK/stubs:$WORK/base" bash "$INIT_MODULE" alice --yes -- --dry-run 2>&1)"
IN_RC=$?
assert_equals "1" "$IN_RC" "a word after it is not dropped: here it would be a second name"
assert_contains "Too many arguments" "$OUT" "and init says so"

# ── 2. No terminal: no prompt can be shown, so consent must be explicit ────
#
# Without a TTY (CI, a pipe, an agent) cmd_init used to skip the prompt and
# clone and apply the foreign repository. It now requires --yes.
: >"$WORK/chezmoi-calls.log"
# init_no_tty <args...>: cmd_init with stdin from /dev/null; prints the status.
init_no_tty() {
  local rc=0
  (
    export CHEZMOI_SOURCE_DIR="$WORK/headless-src"
    export PATH="$WORK/stubs:$WORK/base"
    export XDG_STATE_HOME="$WORK/headless-state"
    unset DOTFILES_NONINTERACTIVE
    source "$INIT_MODULE"
    cmd_init "$@"
  ) </dev/null >"$WORK/headless.out" 2>&1 || rc=$?
  printf '%s' "$rc"
}

test_start "init_without_tty_refuses_without_yes"
rc="$(init_no_tty alice)"
assert_equals "1|" "$rc|$(cat "$WORK/chezmoi-calls.log")" \
  "with no terminal and no --yes, nothing is cloned or applied"
assert_contains "--yes" "$(cat "$WORK/headless.out")" "the refusal says how to consent"

test_start "init_noninteractive_refuses_without_yes"
rc="$(DOTFILES_NONINTERACTIVE=1 init_no_tty alice --no-apply)"
assert_equals "1|" "$rc|$(cat "$WORK/chezmoi-calls.log")" \
  "DOTFILES_NONINTERACTIVE is not consent either, even for a clone only"

test_start "init_dry_run_shows_the_plan"
assert_equals "0" "$(init_no_tty alice --dry-run)" "it needs no consent"
assert_true "grep -Eq 'Apply after\? +yes' '$WORK/headless.out'" "it would apply"
assert_equals "0" "$(init_no_tty alice --dry-run --no-apply)" "nor with --no-apply"
assert_true "grep -Eq 'Apply after\? +no' '$WORK/headless.out'" "and then it would not"

test_start "init_without_tty_proceeds_with_yes"
rc="$(init_no_tty alice --yes)"
assert_equals "0" "$rc" "--yes is explicit consent"
assert_contains "init" "$(cat "$WORK/chezmoi-calls.log")" "and chezmoi is run"

test_start "init_reports_an_apply_that_fails"
printf '#!/bin/sh\n[ "$1" != apply ] || exit 3\n' >"$WORK/stubs/chezmoi"
rm -rf "${WORK:?}/headless-state" # the lock of the run above names this process
assert_equals "3" "$(init_no_tty alice --yes)" "with chezmoi's status"
assert_contains "chezmoi exited 3" "$(cat "$WORK/headless.out")" "and says so"
assert_not_contains "complete" "$(cat "$WORK/headless.out")" "it is not complete"
chezmoi_stand_in

# ── 3. The trust prompt, on a real terminal ────────────────────────────────
TTY_FORM=""
printf '#!/bin/sh\n[ -t 0 ] && echo TTY_PROBE_OK\n' >"$WORK/tty-probe.sh"
chmod +x "$WORK/tty-probe.sh"
for _attempt in 1 2 3; do
  if script -qec "$WORK/tty-probe.sh" /dev/null </dev/null 2>/dev/null | tr -d '\r' |
    grep -q TTY_PROBE_OK; then
    TTY_FORM="util-linux"
    break
  fi
  if script -q /dev/null "$WORK/tty-probe.sh" </dev/null 2>/dev/null | tr -d '\r' |
    grep -q TTY_PROBE_OK; then
    TTY_FORM="bsd"
    break
  fi
done
unset _attempt

if [[ -z "$TTY_FORM" ]]; then
  echo "SKIP: no pseudo-terminal here"
  print_summary
  exit 0
fi

cat >"$WORK/init-runner.sh" <<RUNNER
#!/usr/bin/env bash
set -uo pipefail
export CHEZMOI_SOURCE_DIR="$WORK/src"
export PATH="$WORK/stubs:$WORK/base"
export NO_COLOR=1 DOTFILES_SHOW_LOGO=0
unset DOTFILES_NONINTERACTIVE CI
# init.sh sets errexit when sourced, so the status has to be caught rather
# than read from \$? after the fact.
source "$INIT_MODULE"
rc=0
cmd_init alice --force || rc=\$?
printf 'INIT_RC=%s\n' "\$rc"
RUNNER
chmod +x "$WORK/init-runner.sh"

# init_on_tty <answer> — run cmd_init on a pty, feeding <answer> to the prompt.
INIT_OUT=""
init_on_tty() {
  local answer="$1" attempt
  for attempt in 1 2 3; do
    if [[ "$TTY_FORM" == "util-linux" ]]; then
      INIT_OUT="$({
        sleep 1
        printf '%s\n' "$answer"
        sleep 1
      } |
        script -qec "$WORK/init-runner.sh" /dev/null 2>&1 | tr -d '\r')"
    else
      INIT_OUT="$({
        sleep 1
        printf '%s\n' "$answer"
        sleep 1
      } |
        script -q /dev/null "$WORK/init-runner.sh" 2>&1 | tr -d '\r')"
    fi
    [[ -n "$INIT_OUT" ]] && break
  done
}

test_start "init_aborts_when_the_prompt_is_declined"
init_on_tty "n"
assert_contains "aborted by user" "$INIT_OUT" \
  "declining the trust prompt should abort the bootstrap"
assert_contains "INIT_RC=1" "$INIT_OUT" "and report a non-zero status"

test_start "init_proceeds_when_the_prompt_is_accepted"
init_on_tty "y"
assert_contains "INIT_RC=0" "$INIT_OUT" \
  "accepting the trust prompt should let the bootstrap run"
assert_contains "chezmoi init" "$INIT_OUT" \
  "and hand the resolved URL to chezmoi"

print_summary
