#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC2016 # expanded by the inner bash
# What our scripts do on a system other than this one: the bash 3.2 of macOS,
# a system without /proc, one with its passwords in the macOS keychain. The
# functions are ours; the word that tells the systems apart, or the command of
# the other system, is a stand-in.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/in_new_home.sh"

# elsewhere FILE NAMES THIS THAT SCRIPT: with_functions, with the word THIS of
# FILE changed to THAT.
elsewhere() {
  local part
  part="$(mktemp "$WORK/part.XXXXXX")"
  # shellcheck disable=SC2086 # names are words
  trace_functions "$REPO_ROOT/$1" "$part" $2
  sed "s|$3|$4|g" "$part" >"$part.new" && cat "$part.new" >"$part"
  _in_new_home "$part" "$5"
}
now='20[0-9][0-9]-[01][0-9]-[0-3][0-9]T[0-2][0-9]:[0-5][0-9]:[0-5][0-9]Z'
# is_time TEXT: whether TEXT is a time as our records have it.
is_time() { [[ "$1" =~ ^$now$ ]] && echo yes || echo "no: $1"; }

test_start "an_old_bash_tells_the_same_time"
elsewhere lib/dot/log.sh _dot_log_time BASH_VERSINFO OLD 'OLD=(3 2); _dot_log_time; echo "$REPLY"'
assert_equals "yes" "$(is_time "$OUT")" "in a line of the log"
elsewhere plugins/cli/libexec/hook.sh _hook_now BASH_VERSINFO OLD 'OLD=(3 2); _hook_now; echo "$H_NOW"'
assert_equals "yes" "$(is_time "$OUT")" "in the record of a session"

test_start "an_old_bash_finds_the_same_time_yesterday"
elsewhere plugins/cli/libexec/hook.sh _hook_cutoff EPOCHSECONDS NONE '
  now="$(date +%s)"; _hook_cutoff; old="$H_CUT"; ((BASH_VERSINFO[0] < 5)) || { NONE="$now"; _hook_cutoff; }; [[ ! "$H_CUT" < "$old" ]] && echo "${old%%T*} $(($(date +%s) - now < 60))"'
yesterday="$(date -u -d '24 hours ago' +%Y-%m-%d 2>/dev/null || date -u -v-24H +%Y-%m-%d)"
assert_equals "0|$yesterday 1" "$RC|$OUT" "as a new one, which counts from the clock"

test_start "a_hook_finds_the_terminal_of_an_ancestor"
# A /dev with a terminal of ours, and a tty that cannot be opened.
mkdir -p "$WORK/dev/tty"
ln -s /dev/null "$WORK/dev/null"
: >"$WORK/dev/pts9"
elsewhere plugins/cli/libexec/hook.sh _hook_tty /dev/ "$WORK/dev/" '
  ps() { printf "%s 77 ?\n77 78 ?\n78 1 pts9\n" "$PPID"; }
  _hook_tty || true; echo "tty:$H_TTY"'
assert_equals "0|tty:$WORK/dev/pts9" "$RC|$OUT" "that of the parent of its parent"
elsewhere plugins/cli/libexec/hook.sh _hook_tty /dev/ "$WORK/dev/" '
  ps() { printf "%s 77 ?\n77 1 ?\n1 0 pts9\n" "$PPID"; }
  _hook_tty || true; echo "tty:$H_TTY"'
assert_equals "0|tty:" "$RC|$OUT" "none, when only the first process of all has one"

test_start "a_record_that_cannot_be_kept_leaves_nothing"
with_functions plugins/cli/libexec/hook.sh _hook_write '
  mv() { return 1; }
  _hook_write claude one "{}"; ls -A state/dot/cli/agents/claude | wc -l | tr -d " "'
assert_equals "0|0" "$RC|$OUT" "no half of a file stays"

test_start "a_record_that_cannot_be_read_is_named"
with_functions plugins/cli/libexec/hook.sh _hook_status_files '
  mkdir -p state/dot/cli/agents/claude; cd state/dot/cli/agents/claude; echo "{}" >a.json; echo "{}" >b.json; chmod 0 a.json
  _hook_status_files; echo "$H_UNREAD ${#H_FILES[@]} ${H_FILES[0]##*/}"'
if [[ "$(id -u)" == 0 ]]; then
  test_skip "root can read any file"
else
  assert_equals "0|dot cli hook status: cannot read $H/state/dot/cli/agents/claude/a.json
1 1 b.json" "$RC|$OUT" "and the others are shown"
fi

test_start "a_process_is_known_by_its_start_without_proc"
elsewhere plugins/agent/libexec/incident.sh "_inc_born _inc_cwd" /proc /no-proc '
  ps() { [[ "$*" == "-o lstart= -p 42" ]] && echo "Tue Dec 29  10:00:00   2026  "; }
  lsof() { [[ "$*" == "-a -d cwd -p 42 -Fn" ]] && printf "p42\nfcwd\nn/work/a b\n"; }
  echo "$(_inc_born 42)|$(_inc_cwd 42)|$(_inc_born 43)|$(_inc_cwd 43)"'
assert_equals "0|Tue Dec 29 10:00:00 2026|/work/a b||" "$RC|$OUT" "from ps, its folder from lsof, and nothing of one that is gone"

test_start "a_lock_knows_its_holder_without_proc"
elsewhere lib/dot/lock.sh _dot_lock_alive /proc /no-proc '
  kill() { return 1; }; ps() { [[ "$*" == "-p 42" ]]; }
  for pid in 42 43; do _dot_lock_alive "$pid" && echo "$pid runs" || echo "$pid is gone"; done'
assert_equals "0|42 runs
43 is gone" "$RC|$OUT" "from ps, when the holder is another user and cannot be signalled"

test_start "a_new_file_in_this_folder_has_its_whole_path"
with_lib lib/dot/agent-sandbox-paths.sh 'REPLY=""; _sbx_real new-file'
assert_equals "0|$H/new-file" "$RC|$OUT" "a name alone is one in the folder we are in"

test_start "the_gateway_never_signals_everybody"
with_functions defaults/dot_local/bin/executable_dot-ai-proxy "proxy_stop" '
  _running_pid() { echo 1; }; err() { echo "$*"; }; kill() { echo "kill $*"; }
  rc=0; proxy_stop || rc=$?; echo "status $rc"'
assert_equals "0|Refusing to signal pid 1
status 1" "$RC|$OUT" "whatever number it is given"

# A security(1) that fails; each test says whether the item changed before.
KEYCHAIN='
  DOT_SECRETS_SERVICE_PREFIX=dot
  security() { cat >/dev/null; echo "SecKeychain: failed" >&2; return 1; }'

test_start "a_keychain_that_fails_says_what_became_of_the_value"
for became in "1:failed to store secret in the keychain: api still has its old value" \
  "2:the keychain changed api and then reported a failure: set it again" "3:failed to store secret in the keychain: api"; do
  with_lib plugins/secret/libexec/secret/secrets_provider.sh "$KEYCHAIN
    dot_secrets_keychain_date() { :; }
    dot_secrets_keychain_verdict() { return ${became%%:*}; }
    dot_secrets_store_macos api hunter2 || echo \"status \$?\""
  assert_equals "0|SecKeychain: failed
${became#*:}
status 1" "$RC|$OUT" "verdict ${became%%:*}"
done

test_start "a_value_too_long_for_the_keychain_is_not_cut"
with_lib plugins/secret/libexec/secret/secrets_provider.sh "$KEYCHAIN
  dot_secrets_keychain_date() { echo asked; }
  dot_secrets_store_macos api \"\$(printf '%05000d' 0)\" || echo \"status \$?\""
assert_equals "0|the value of api is too long for the keychain: nothing was changed
status 1" "$RC|$OUT" "it is refused before security is asked"

test_start "a_value_is_read_from_the_keychain"
with_lib plugins/secret/libexec/secret/secrets_provider.sh '
  dot_secrets_get_macos() { echo "from the keychain: $1"; }
  _dot_secrets_fetch_by_provider macos-keychain api'
assert_equals "0|from the keychain: api" "$RC|$OUT" "when that is where secrets are"

print_summary
