#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# An update holds chezmoi's lock, and the theme job starts at that moment: it
# waits for the update and then does its work, where it gave up before.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

mkdir -p "$WORK/bin" "$WORK/home"
# A chezmoi that says for its first $BUSY calls what the real one says then.
cat >"$WORK/bin/chezmoi" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
if (($(wc -l <"$CALLS") <= BUSY)); then
  echo "chezmoi: timeout obtaining persistent state lock, is another instance of chezmoi running?" >&2
  exit 1
fi
echo "said: $*"
[[ -z "$FAULT" ]] || { echo "$FAULT" >&2 && exit 17; }
EOF
chmod +x "${WORK:?}/bin/chezmoi"

# waiting [NAME=VALUE...]: "exit status|stdout|stderr|calls" of one question.
waiting() {
  local rc=0 out
  : >"$WORK/calls"
  out="$(env -u CHEZMOI PATH="$WORK/bin:$PATH" HOME="$WORK/home" CALLS="$WORK/calls" BUSY=0 FAULT='' "$@" \
    "$BASH" -c 'set -euo pipefail; source "$1"; _theme_chezmoi_waiting status "a b"' _ \
    "$REPO_ROOT/plugins/theme/libexec/sync/render.sh" 2>"$WORK/err")" || rc=$?
  printf '%s|%s|%s|%s' "$rc" "$out" "$(cut -c1-34 "$WORK/err")" "$(wc -l <"$WORK/calls" | tr -d ' ')"
}
locked="chezmoi: timeout obtaining persist"

test_start "without_another_chezmoi_it_is_asked_once"
assert_equals "0|said: status a b||1" "$(waiting)" "its answer, and nothing else"

test_start "it_waits_while_another_chezmoi_holds_the_lock"
assert_equals "0|said: status a b||3" "$(waiting BUSY=2)" "asked again until it answers"

test_start "it_does_not_wait_for_ever"
assert_equals "1||$locked|2" "$(waiting BUSY=9 DOT_THEME_CHEZMOI_WAIT=1)" "then it says why it gave up"

test_start "a_script_that_chezmoi_runs_does_not_wait_for_its_own_chezmoi"
assert_equals "1||$locked|1" "$(waiting BUSY=9 CHEZMOI=1)" "that one holds the lock until the script ends"

test_start "another_fault_is_told_at_once"
assert_equals "17|said: status a b|template error|1" "$(waiting FAULT='template error')" "with what chezmoi said"

print_summary
