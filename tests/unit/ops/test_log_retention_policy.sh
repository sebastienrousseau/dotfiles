#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# PRIVACY.md's table of what is kept and for how long (D22, P2.5), against
# plugins/system/libexec/log-rotate.sh, which `dot system clean --logs`, the
# maintenance job and `dot config apply` (test_chezmoi_apply_phases.sh) run. Each store is written where its
# own writer puts it: the cleaner once pruned two folders nothing writes to,
# and its test wrote there too, while the gateway's usage log grew forever.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$REPO_ROOT/tests/framework/assertions.sh"

ROTATE="$REPO_ROOT/plugins/system/libexec/log-rotate.sh"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/log-retention.XXXXXX")"
trap 'rm -rf "${WORK:?}"' EXIT
export HOME="$WORK/home"
export XDG_STATE_HOME="$HOME/.local/state"
unset DOT_LOG_RETENTION_DAYS DOT_AUDIT_RETENTION_DAYS
S="$XDG_STATE_HOME/dot"
mkdir -p "$S/ai/serve" "$S/security" "$S/fleet" "$S/agent/checkpoints" "$S/config"

# ago <days> [format]: the time that many days ago.
ago() {
  local f="${2:-%Y-%m-%dT%H:%M:%SZ}"
  date -u -d "-$1 days" "+$f" 2>/dev/null || date -u -v"-${1}d" "+$f"
}
# kept <store>: the days PRIVACY.md promises for it.
kept() {
  grep -F "| \`$1\` |" "$REPO_ROOT/PRIVACY.md" | awk -F'|' '{ print $4 }' | grep -oE '[0-9]+' | head -n 1
}
# lines <file>: how many it has; none when it is gone.
lines() { if [[ -f "$1" ]]; then grep -c . "$1"; else echo gone; fi; }

LOGS="$(kept '<domain>/log.jsonl')"
AUDIT="$(kept 'ai/serve/usage*.jsonl')"

test_start "privacy_md_says_how_long"
assert_equals "30 90 90 90 90" "$LOGS $AUDIT $(kept 'security/*.log') $(kept fleet/drift-history.jsonl) $(kept agent/checkpoints/)" \
  "one figure for each store"

for age in $((LOGS + 2)) $((LOGS - 2)); do
  printf '{"schema":"cli/log.v1","time":"%s","event":"e"}\n' "$(ago "$age")" >>"$S/config/log.jsonl"
done
for age in $((AUDIT + 2)) $((AUDIT - 2)); do
  printf '{"time":"%s","tokens":{"input":1},"model":"m"}\n' "$(ago "$age")" >>"$S/ai/serve/usage.jsonl"
  printf '%s\tbranch=b\tremote=r\treason=none\n' "$(ago "$age")" >>"$S/security/audit-bypass.log"
  # A finding's details follow its dated line, and go or stay with it.
  printf '[%s UTC] [WARN] secrets\nFile: x\n' "$(ago "$age" '%Y-%m-%d %H:%M:%S')" >>"$S/security/security-audit.log"
  printf '{"time":"%s","status":"drifted","files":[\n  "a"\n]}\n' "$(ago "$age")" >>"$S/fleet/drift-history.jsonl"
  touch -t "$(ago "$age" '%Y%m%d%H%M')" "$S/agent/checkpoints/$age.json"
done
printf '{"time":"%s","tokens":{}}\n' "$(ago $((AUDIT + 2)))" >"$S/ai/serve/usage-20260101T000000-1.jsonl"
printf 'secret\n' >"$S/ai/serve/gateway.token"
chmod 600 "$S/ai/serve/usage.jsonl"

# macOS's jobs print here; the names stay, whichever system this runs on.
mkdir -p "$HOME/Library/Logs"
awk 'BEGIN { for (i = 0; i < 60000; i++) print "line " i " of a job" }' | tee "$HOME/Library/Logs/ollama.launchd.log" >"$HOME/Library/Logs/dot-theme-auto.log"
echo "a short one" >"$HOME/Library/Logs/other.log"
exec 7>>"$HOME/Library/Logs/dot-theme-auto.log" # as launchd holds it for the job

test_start "every_store_is_kept_as_long_as_promised"
bash "$ROTATE"
assert_equals "0" "$?" "the cleaner succeeds"
assert_equals "1" "$(lines "$S/config/log.jsonl")" "dot's own log"
assert_equals "1" "$(lines "$S/ai/serve/usage.jsonl")" "the gateway's usage log"
assert_equals "gone" "$(lines "$S/ai/serve/usage-20260101T000000-1.jsonl")" "one it set aside, all of it old"
assert_equals "1" "$(lines "$S/security/audit-bypass.log")" "pushes that skipped the audit"
assert_equals "2" "$(lines "$S/security/security-audit.log")" "the security audit, a finding with its details"
assert_equals "3" "$(lines "$S/fleet/drift-history.jsonl")" "the drift history, also entries of several lines"
assert_equals "$((AUDIT - 2)).json" "$(ls "$S/agent/checkpoints")" "an agent run's checkpoint"
assert_contains "$(ago $((AUDIT - 2)) %Y-%m-%d)" "$(cat "$S/security/audit-bypass.log")" "it is the newer line that stays"
assert_equals "secret" "$(cat "$S/ai/serve/gateway.token")" "nothing else in those folders is touched"
assert_equals "-rw-------" "$(ls -l "$S/ai/serve/usage.jsonl" | cut -c1-10)" "a log written again stays private"

# The gateway itself, so that a change of its file names or format shows here.
if command -v python3 >/dev/null 2>&1; then
  test_start "the_gateway_s_own_files_are_the_ones_pruned"
  METER="$(cd "$REPO_ROOT" && git ls-files 2>/dev/null | grep '/gateway_meter\.py$' | head -n 1)"
  [[ -n "$METER" ]] || METER="defaults/dot_local/share/dot-ai-serve/gateway_meter.py"
  rm -f "$S"/ai/serve/usage*.jsonl
  python3 -c '
import sys, time
sys.path.insert(0, sys.argv[1])
import gateway_meter
real = time.gmtime
def record(days, limit):
    meter = gateway_meter.Meter({}, 0, sys.argv[2])
    meter.log_max = limit
    time.gmtime = lambda *a: real(time.time() - days * 86400)
    meter.record("m", 1, 1, False, False, {"input_tokens": 1, "output_tokens": 1}, time.time())
record(100, 10**9)
record(100, 1)
record(1, 1)
record(100, 10**9)' "$REPO_ROOT/$(dirname "$METER")" "$S/ai/serve/usage.jsonl"
  before="$(cat "$S"/ai/serve/usage*.jsonl | grep -c .)"
  bash "$ROTATE"
  assert_equals "4 1" "$before $(cat "$S"/ai/serve/usage*.jsonl | grep -c .)" "of four requests, yesterday's stays"
  assert_equals "1" "$(find "$S/ai/serve" -name 'usage*.jsonl' | wc -l | tr -d ' ')" "and no empty log"
fi

test_start "the_days_can_be_set"
printf '%s\tbranch=b\n' "$(ago 5)" >"$S/security/audit-bypass.log"
DOT_AUDIT_RETENTION_DAYS=10 bash "$ROTATE"
assert_equals "1" "$(lines "$S/security/audit-bypass.log")" "five days old, ten kept"
DOT_AUDIT_RETENTION_DAYS=3 bash "$ROTATE"
assert_equals "" "$(cat "$S/security/audit-bypass.log")" "three kept"
printf '%s\tbranch=b\n' "$(ago 999)" >"$S/security/audit-bypass.log"
DOT_AUDIT_RETENTION_DAYS=soon bash "$ROTATE" 2>/dev/null
assert_equals "1 1" "$? $(lines "$S/security/audit-bypass.log")" "a value that is no number fails and deletes nothing"

for bad in 9x x9; do
  (source "$REPO_ROOT/lib/dot/log.sh" && dot_log_prune_dated "$bad" "$S/security/audit-bypass.log")
  assert_equals "64 1" "$? $(lines "$S/security/audit-bypass.log")" "'$bad' is a usage error"
done

test_start "every_kind_of_date_can_say_when"
real_date="$(type -P date)"
# date_like KIND: the cutoff of 7 days, with a date that knows only what KIND's
# does. All of them answer for the same second.
date_like() (
  date() {
    case "$1:$KIND:$*" in
      +%s:*) echo 1700000000 ;;
      *:bsd:*\ -v-7d\ *) echo 2023-11-07T22:13:20Z ;;
      *:busybox:*\ -d\ @1699395200\ *) echo 2023-11-07T22:13:20Z ;;
      *:gnu:*\ -d\ *) "$real_date" "$@" ;;
      *) echo "date: invalid" >&2 && return 1 ;;
    esac
  }
  KIND="$1"
  source "$REPO_ROOT/lib/dot/log.sh"
  _dot_log_cutoff "${2:-7}"
)
kinds="bsd busybox"
! date --version >/dev/null 2>&1 || kinds+=" gnu"
for kind in $kinds; do
  assert_equals "2023-11-07T22:13:20Z" "$(date_like "$kind" 2>&1)" "$kind"
done
date_like none >/dev/null 2>&1
assert_equals "1" "$?" "one that can do neither fails, and nothing is pruned"

test_start "what_background_jobs_print_does_not_grow_for_ever"
echo "a later line" >&7
exec 7>&-
for log in dot-theme-auto ollama.launchd; do
  file="$HOME/Library/Logs/$log.log"
  assert_true "[[ $(wc -c <"$file") -lt 300000 ]]" "$log.log is cut"
  assert_file_contains "$file" "line 59999 of a job" "and keeps its last lines"
done
assert_equals "a later line" "$(tail -n 1 "$HOME/Library/Logs/dot-theme-auto.log")" "the job goes on in the same file"
assert_true "head -n 1 '$HOME/Library/Logs/dot-theme-auto.log' | grep -q '^line'" "which begins with a whole line"

test_start "a_machine_that_keeps_nothing_yet"
rm -rf "${S:?}"
bash "$ROTATE"
assert_equals "0" "$?" "there is nothing to do"

test_summary
