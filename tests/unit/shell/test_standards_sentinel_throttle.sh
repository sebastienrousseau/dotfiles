#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The standards sentinel (rc.d/45-standards.zsh) runs a Python check that
# took 271 ms of every zsh start on a Mac whose standards had drifted. No
# shell waits for it now: it runs in the background, at most once a day while
# the standards are in sync, and a drift it found is shown by the next shells.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

SENTINEL="$REPO_ROOT/defaults/dot_config/zsh/rc.d/45-standards.zsh"

if ! command -v zsh >/dev/null 2>&1; then
  echo "SKIP: zsh is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT
mkdir -p "$SANDBOX/bin" "$SANDBOX/home"
CALLS="$SANDBOX/calls.log"
STAMP="$SANDBOX/home/.cache/dotfiles/standards-check.stamp"
DRIFT="$SANDBOX/home/.cache/dotfiles/standards-check.drift"

# A stub standards-sync: records each call, takes $STUB_SLEEP seconds, names
# a drifted file when it is to exit with a non-zero $STUB_RC.
cat >"$SANDBOX/bin/standards-sync" <<EOF
#!/bin/sh
sleep "\${STUB_SLEEP:-0}"
[ "\${STUB_RC:-0}" = 0 ] || echo "[DRIFT] AGENTS.md"
echo "\$* \${STANDARDS_TARGETS:-}" >>"$CALLS"
exit "\${STUB_RC:-0}"
EOF
chmod +x "$SANDBOX/bin/standards-sync"

# new_shell [VAR=value...]: source the sentinel as a fresh interactive zsh
# would; OUT is what the user sees.
new_shell() {
  OUT="$(env -i HOME="$SANDBOX/home" PATH="$SANDBOX/bin:/usr/bin:/bin" "$@" \
    zsh -f -c "source '$SENTINEL'" 2>&1)"
}
calls() { [[ -f "$CALLS" ]] && wc -l <"$CALLS" | tr -d ' ' || echo 0; }
# settled TEST: wait up to 10 s for the background check to make TEST true.
settled() {
  local _
  for _ in $(seq 1 100); do
    eval "$1" && return 0
    sleep 0.1
  done
  return 1
}

test_start "sentinel_is_valid_zsh"
assert_exit_code 0 "zsh -n '$SENTINEL'"

test_start "first_shell_runs_the_check"
new_shell
settled "[[ -f '$STAMP' ]]"
assert_equals "0|1|--check --quiet $SANDBOX/home/Code" "$?|$(calls)|$(head -1 "$CALLS")" "the first shell checks ~/Code, and a pass is remembered"

test_start "a_passing_check_is_not_repeated_within_a_day"
new_shell
new_shell
sleep 0.5
assert_equals "1|" "$(calls)|$OUT" "later shells reuse the passing result and say nothing"

test_start "a_day_old_result_is_checked_again"
touch -t "$(date -v-25H +%Y%m%d%H%M 2>/dev/null || date -d '25 hours ago' +%Y%m%d%H%M)" "$STAMP"
new_shell
settled "[[ \$(calls) == 2 ]]"
assert_equals "2" "$(calls)" "a stale stamp triggers a new check"

test_start "no_shell_waits_for_the_check"
rm -f "$STAMP" "$CALLS"
new_shell STUB_SLEEP=2 STUB_RC=1
assert_equals "0" "$(calls)" "the shell is ready before a slow check ends"
settled "[[ -s '$DRIFT' ]]"
assert_equals 0 $? "and the check still finishes"

test_start "drift_is_reported_in_every_shell"
for _ in 1 2; do
  new_shell STUB_RC=1
  assert_contains "[DRIFT] AGENTS.md" "$OUT" "the drift last found is shown"
done
settled "[[ \$(calls) == 3 ]]"
assert_equals "3" "$(calls)" "and each shell checks again"

test_start "the_warning_ends_once_the_standards_are_in_sync"
settled "! compgen -G '$DRIFT.*' >/dev/null"
new_shell
settled "[[ -f '$STAMP' && ! -e '$DRIFT' ]]"
assert_equals 0 $? "a pass removes the remembered drift"
new_shell
assert_equals "" "$OUT" "so the next shell says nothing"

test_start "drift_does_not_fail_shell_startup"
rm -f "$STAMP"
assert_exit_code 0 "env -i HOME='$SANDBOX/home' PATH='$SANDBOX/bin:/usr/bin:/bin' STUB_RC=1 zsh -f -c \"source '$SENTINEL'\""
settled "[[ -s '$DRIFT' ]]"

test_start "opt_out_skips_the_check"
rm -f "$STAMP" "$CALLS"
new_shell DOTFILES_STANDARDS_CHECK=0
sleep 0.5
assert_equals "0|" "$(calls)|$OUT" "DOTFILES_STANDARDS_CHECK=0 runs nothing and says nothing"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
