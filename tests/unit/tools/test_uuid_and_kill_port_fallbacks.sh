#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1090,SC1091,SC2034
# The tool-detection fallbacks in uuid and kill-port.
#
# uuid prefers uuidgen and kill-port prefers lsof; both are present on every
# machine the suite runs on, so the arms behind them had never executed. Each
# case here hands the script a PATH carrying only the tool it wants found.
#
# kill-port's process lookup is answered by stubs that report no process, so
# nothing on the host is ever signalled.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"
source "$SCRIPT_DIR/../../framework/coverage_helpers.sh"
source "$SCRIPT_DIR/../../framework/module_fixture.sh"

BIN_DIR="$REPO_ROOT/defaults/dot_local/bin"

WORK="$(mktemp -d -t uuidkp.XXXXXX)"
cov_setup_sandbox
trap 'rm -rf "$WORK"; cov_teardown_sandbox' EXIT

mkdir -p "$WORK/stubs"
dot_fixture_basebin "$WORK/base" od
rm -f "$WORK/base/uuidgen" "$WORK/base/lsof" "$WORK/base/ss" "$WORK/base/netstat"

UK_OUT=""
UK_RC=0
uk_run() {
  local script="$1"
  shift
  UK_RC=0
  UK_OUT="$(
    PATH="$WORK/stubs:$WORK/base" NO_COLOR=1 \
      "${BASH:-bash}" "$BIN_DIR/$script" "$@" 2>&1 </dev/null
  )" || UK_RC=$?
}

# ── 1. uuid without uuidgen ────────────────────────────────────────────────
# With uuidgen stubbed away, `uuid` tries the kernel source first and only
# then `od -x -N 16 /dev/urandom | head -1 | awk …`.
#
#   Linux   /proc/sys/kernel/random/uuid exists, so a real id is produced
#           and the fallback is never reached.
#   macOS   neither source exists, so the fallback runs. It used to read
#           /dev/urandom unbounded and rely on SIGPIPE from head's exit to
#           stop od; where SIGPIPE is ignored (GitHub's runners) od read
#           forever and a CI lane burned six hours on exactly this. `-N 16`
#           bounds the read, so the fallback is exercised here with the
#           signal ignored and a time limit: it must finish and produce an id.
if [[ -r /proc/sys/kernel/random/uuid ]]; then
  test_start "uuid_uses_the_kernel_source_when_uuidgen_is_absent"
  uk_run executable_uuid
  assert_equals "0" "$UK_RC" "the kernel source should produce an id"
  assert_true "[[ \"\$UK_OUT\" =~ ^[0-9a-fA-F-]{36}$ ]]" \
    "and it should be a well-formed uuid"
else
  test_start "uuid_urandom_fallback_finishes_with_sigpipe_ignored"
  UK_RC=0
  UK_OUT="$(run_with_timeout 20 bash -c '
    trap "" PIPE
    PATH="$1/stubs:$1/base" NO_COLOR=1 bash "$2/executable_uuid" 2>&1 </dev/null' _ "$WORK" "$BIN_DIR")" || UK_RC=$?
  assert_not_equals "124" "$UK_RC" "the fallback finishes (124 = od read /dev/urandom until the bound)"
  assert_equals "0" "$UK_RC" "the fallback produces an id"
  assert_true "[[ \"\$UK_OUT\" =~ ^[0-9a-f-]{36}$ ]]" \
    "and it is a well-formed lowercase uuid"
fi

# lsof answers "nothing there" with exit 1, which used to end the script
# before it could say so.
test_start "kill_port_reports_a_free_port_with_lsof"
printf '#!/bin/sh\nexit 1\n' >"$WORK/stubs/lsof"
chmod +x "$WORK/stubs/lsof"
uk_run executable_kill-port 3000
assert_equals "0 No process found on port 3000" "$UK_RC $UK_OUT" "a free port is not an error"
rm -f "$WORK/stubs/lsof"

test_start "kill_port_names_the_missing_tools"
uk_run executable_kill-port 3000
assert_equals "1 Error: No supported tool found (lsof, ss, or netstat required)" "$UK_RC $UK_OUT" \
  "without any lookup tool it says which it needs"

# ── 2. kill-port: the listener, and nothing else ───────────────────────────
#
# A real server and a real client connected to it. ss and netstat answer with
# the lines they print on Linux, so this holds on macOS and with any awk.
cat >"$WORK/pair.py" <<'EOF'
import os, socket, sys, time
server = socket.socket()
server.bind(("127.0.0.1", 0))
server.listen(5)
port = server.getsockname()[1]
if os.fork() == 0:
    client = socket.create_connection(("127.0.0.1", port))
    server.close()
    open(sys.argv[1] + "/client", "w").write("%d\n" % os.getpid())
    time.sleep(60)
    os._exit(0)
peer = server.accept()
open(sys.argv[1] + "/server", "w").write("%d %d\n" % (os.getpid(), port))
time.sleep(60)
EOF
SERVER="" CLIENT="" PORT=""

# start_pair: a server on a free port and a client of it.
start_pair() {
  rm -f "$WORK/server" "$WORK/client"
  python3 "$WORK/pair.py" "$WORK" &
  for _ in $(seq 100); do
    [[ -s "$WORK/server" && -s "$WORK/client" ]] && break
    sleep 0.1
  done
  read -r SERVER PORT <"$WORK/server"
  CLIENT="$(cat "$WORK/client")"
}

# judge TOOL: the server is gone, the client is not.
judge() {
  local gone=no
  for _ in $(seq 50); do
    kill -0 "$SERVER" 2>/dev/null || gone=yes
    [[ "$gone" == no ]] || break
    sleep 0.1
  done
  assert_equals "yes" "$gone" "$1: the process that listens is stopped"
  assert_contains "Killed PID $SERVER" "$UK_OUT" "and named"
  assert_not_contains "PID $CLIENT" "$UK_OUT" "the one connected to it is not"
  assert_true "kill -0 $CLIENT" "and still runs"
  kill "$CLIENT" 2>/dev/null
}

# stub NAME TEXT: a lookup tool that prints TEXT.
stub() {
  printf '#!/bin/sh\ncat <<"EOF"\n%s\nEOF\n' "$2" >"$WORK/stubs/$1"
  chmod +x "$WORK/stubs/$1"
}

test_start "kill_port_stops_only_the_listener_with_lsof"
if command -v lsof >/dev/null; then
  start_pair
  ln -s "$(command -v lsof)" "$WORK/stubs/lsof"
  uk_run executable_kill-port "$PORT"
  judge lsof
  rm -f "$WORK/stubs/lsof"
else
  echo "  lsof not installed: skipped"
fi

test_start "kill_port_stops_only_the_listener_with_ss"
start_pair
stub ss "State  Recv-Q Send-Q Local Address:Port Peer Address:Port Process
LISTEN 0      5          127.0.0.1:$PORT      0.0.0.0:*    users:((\"python3\",pid=$SERVER,fd=3),(\"python3\",pid=$SERVER,fd=4))"
uk_run executable_kill-port "$PORT"
judge ss
assert_equals "1" "$(grep -c "Killed PID" <<<"$UK_OUT")" "a process with two sockets is stopped once"
stub ss "State  Recv-Q Send-Q Local Address:Port Peer Address:Port Process"
uk_run executable_kill-port 3000
assert_equals "0 No process found on port 3000" "$UK_RC $UK_OUT" "a free port is not an error"
rm -f "$WORK/stubs/ss"

test_start "kill_port_stops_only_the_listener_with_netstat"
start_pair
sleep 60 &
OTHER=$!
stub netstat "tcp   0  0 127.0.0.1:${PORT}0   0.0.0.0:*   LISTEN   $OTHER/other
tcp   0  0 127.0.0.1:$PORT   0.0.0.0:*   LISTEN   $SERVER/python3
tcp   0  0 0.0.0.0:$PORT   0.0.0.0:*   LISTEN   -"
uk_run executable_kill-port "$PORT"
judge netstat
assert_true "kill -0 $OTHER" "a port that starts with the same digits is left alone"
kill "$OTHER" 2>/dev/null
rm -f "$WORK/stubs/netstat"

test_start "kill_port_force"
bash -c 'trap "" TERM; echo ready >"$0/stubborn"; while :; do sleep 0.2; done' "$WORK" &
STUBBORN=$!
until [[ -s "$WORK/stubborn" ]]; do sleep 0.1; done
stub lsof "$STUBBORN"
uk_run executable_kill-port 3000
assert_true "kill -0 $STUBBORN" "a process may ignore the first signal"
uk_run executable_kill-port 3000 --force
assert_contains "Force killing" "$UK_OUT" "--force says so"
wait "$STUBBORN" 2>/dev/null
assert_equals "137" "$?" "and sends the one it cannot ignore"
assert_contains "Failed to kill PID $STUBBORN" "$(uk_run executable_kill-port 3000 && echo "$UK_OUT")" "a process that has gone is reported"
assert_contains "PID: $STUBBORN" "$(uk_run executable_kill-port 3000 && echo "$UK_OUT")" "by its number"
rm -f "$WORK/stubs/lsof"

test_start "kill_port_refuses"
for bad in 0 65536 x80 80x -1 ""; do
  uk_run executable_kill-port "$bad"
  assert_equals "1 Error: Invalid port number: $bad" "$UK_RC $UK_OUT" "'$bad' is not a port"
done
stub lsof ""
for good in 1 65535; do
  uk_run executable_kill-port "$good"
  assert_equals "0 No process found on port $good" "$UK_RC $UK_OUT" "$good is one"
done

print_summary
