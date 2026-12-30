#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# No test file sees the home folder of whoever runs it: tests/framework/home_env.sh.
#
# A Go test replaced a developer's saved chat with its own text. HOME was a
# sandbox, but the shell exports XDG_STATE_HOME, and that still named the real
# folder.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/test-home.XXXXXX")" && pwd)"
trap 'rm -rf "${WORK:?}"' EXIT
mkdir -p "$WORK/tests/unit/fixture" "$WORK/real/state" "$WORK/tmp"
cp -R "$REPO_ROOT/tests/framework" "$WORK/tests/framework"
echo "the real chat" >"$WORK/real/state/chat"
for name in one two; do
  cat >"$WORK/tests/unit/fixture/test_home_$name.sh" <<E2
#!/usr/bin/env bash
source "$WORK/tests/framework/assertions.sh"
echo "a test's chat" >"\${XDG_STATE_HOME:-\$HOME}/chat"
printf '%s|%s|%s|%s\n' "\$HOME" "\${DISPLAY:-}\${WAYLAND_DISPLAY:-}\${XDG_RUNTIME_DIR:-}" "\$*" "\$(ls -A "\$HOME" | tr '\n' ' ')" >>"$WORK/seen"
echo "RESULTS:1:1:0"
exit \${TEST_ENDS_WITH:-0}
E2
done

# Without mise's shims, which make folders in a home that they do not know.
plain_path="$(printf '%s' "$PATH" | tr ':' '\n' | grep -v '/mise/shims$' | tr '\n' ':')"

# as_developer <command...>: run it as from a desktop shell with its own
# folders, which must stay as they are. Sets rc and out.
as_developer() {
  : >"$WORK/seen"
  rc=0
  out="$(env -u DOT_TEST_HOME HOME="$WORK/real" PATH="${plain_path%:}" XDG_STATE_HOME="$WORK/real/state" TMPDIR="$WORK/tmp" \
    DISPLAY=:7 WAYLAND_DISPLAY=wayland-7 XDG_RUNTIME_DIR="$WORK/real" "$@" 2>&1 </dev/null)" || rc=$?
}
real_is_untouched() {
  assert_equals "the real chat|state" "$(cat "$WORK/real/state/chat")|$(ls -A "$WORK/real" | tr '\n' ' ' | sed 's/ $//')" "$1"
}
homes() { cut -d'|' -f1 "$WORK/seen" | sort -u; }

for jobs in 1 2; do
  test_start "the_runner_gives_each_file_its_own_home_jobs_$jobs"
  as_developer bash "$WORK/tests/framework/test_runner.sh" --unit-only --jobs "$jobs" 'home_*'
  assert_equals "0" "$rc" "the run passes"
  real_is_untouched "the developer's folders are as they were"
  assert_equals "2" "$(homes | grep -vcxF "$WORK/real")" "two files, two homes"
  assert_equals "|chat " "$(cut -d'|' -f2,4 "$WORK/seen" | sort -u)" "no way to the desktop, and nothing from the other file"
  assert_equals "" "$(ls -A "$WORK/tmp" | grep -vxF dotfiles-hermetic-bin)" "nothing is left behind"
done

test_start "a_file_run_by_hand_gets_one_too"
as_developer bash "$WORK/tests/unit/fixture/test_home_one.sh" an argument
assert_equals "0" "$rc" "it passes"
real_is_untouched "the developer's folders are as they were"
assert_equals "1" "$(homes | grep -vcxF "$WORK/real")" "another home, and the file ran once"
assert_equals "|an argument|chat " "$(cut -d'|' -f2- "$WORK/seen")" "it got its arguments"
assert_equals "" "$(ls -A "$WORK/tmp" | grep -vxF dotfiles-hermetic-bin)" "nothing is left behind"

test_start "a_failure_by_hand_is_still_a_failure"
as_developer env TEST_ENDS_WITH=3 bash "$WORK/tests/unit/fixture/test_home_one.sh"
assert_equals "3" "$rc" "the exit status is kept"

echo ""
echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
