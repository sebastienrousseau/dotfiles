#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# scripts/tools/cmatrix.sh and pipes.sh: the options cmatrix gets from the
# environment, and what pipes draws and clears, and that a key, Ctrl-C and TERM each
# end it and give the terminal back.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

WORK="$(mktemp -d -t dot-screensavers.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/host" "$WORK/stubs"
ln -s "$(type -P bash)" "$WORK/host/bash"
printf '#!/bin/sh\necho "cmatrix $*"\nexit 5\n' >"$WORK/stubs/cmatrix"
printf '#!/bin/sh\necho "<clear>"\n' >"$WORK/stubs/clear"
# A 5 by 3 terminal; the other tput commands leave a mark.
printf '#!/bin/sh\ncase "$1" in cols) echo 5 ;; lines) echo 3 ;; *) echo "<tput $1>" ;; esac\n' >"$WORK/stubs/tput"
chmod +x "$WORK"/stubs/*

saver() { # PATH ARGS...
  local path="$1"
  shift
  RC=0
  OUT="$(PATH="$path" bash "$REPO_ROOT/scripts/tools/cmatrix.sh" "$@" 2>&1)" || RC=$?
}

test_start "cmatrix_options"
saver "$WORK/stubs:$PATH" -s
assert_equals "5:cmatrix -b -C green -s" "$RC:$OUT" "green by default; its exit code is returned"
DOTFILES_CMATRIX_COLOR=red DOTFILES_CMATRIX_RAINBOW=1 DOTFILES_CMATRIX_ASYNC=1 saver "$WORK/stubs:$PATH"
assert_equals "5:cmatrix -b -C red -r -a" "$RC:$OUT" "colour, rainbow and async from the environment"
saver "$WORK/host"
assert_equals "1:cmatrix not installed. Install it via brew/apt." "$RC:$OUT" "says when it is missing"

# Input that is no terminal has no keys, so it does not end the pipes: the
# third wait does.
test_start "pipes_without_a_terminal_keeps_drawing"
printf '#!/bin/sh\necho >>"%s"\n[ "$(wc -l <"%s")" -lt 3 ] || kill -TERM "$PPID"\n' "$WORK/waits" "$WORK/waits" >"$WORK/stubs/sleep"
chmod +x "$WORK/stubs/sleep"
RC=0
: >"$WORK/waits"
PATH="$WORK/stubs:$PATH" bash "$REPO_ROOT/scripts/tools/pipes.sh" </dev/null >/dev/null 2>&1 || RC=$?
rm "$WORK/stubs/sleep"
assert_equals "143 3" "$RC $(wc -l <"$WORK/waits" | tr -d ' ')" "until it is stopped"

PY3="$(command -v python3 || true)"
if [[ -z "$PY3" ]]; then
  echo "  (skip) pipes: python3 not available for a pseudo-terminal"
  print_summary
  exit
fi

# pipes RANDOM KEYS: run it on a terminal, with that number for every random
# choice (a file in BASH_ENV makes RANDOM a plain variable). KEYS are typed
# once it draws; TERM as KEYS is the signal. Sets RC to how it ended, OUT to
# what it printed and MODES to whether the terminal's modes are back.
pipes() {
  printf '%s\nunset RANDOM\nRANDOM=%s\n' "${BASH_ENV:+source \"$BASH_ENV\"}" "$1" >"$WORK/env"
  OUT="$(BASH_ENV="$WORK/env" PATH="$WORK/stubs:$PATH" "$PY3" - "$REPO_ROOT/scripts/tools/pipes.sh" "$2" "$WORK/end" <<'PY'
import fcntl, os, pty, select, signal, subprocess, sys, termios, time
script, keys, report = sys.argv[1:]
master, slave = pty.openpty()
before = termios.tcgetattr(master)  # macOS closes the slave with its session
def own_terminal():
    os.setsid()
    signal.signal(signal.SIGINT, signal.SIG_DFL)  # a test run in the background ignores it
    fcntl.ioctl(0, termios.TIOCSCTTY, 0)
child = subprocess.Popen(["bash", script], stdin=slave, stdout=slave, stderr=slave, preexec_fn=own_terminal)
out = b""
def read_until(done, seconds):
    global out
    end = time.time() + seconds
    while time.time() < end and not done():
        if select.select([master], [], [], 0.05)[0]:
            out += os.read(master, 65536)
    return done()
read_until(lambda: b"\x1b[0m" in out, 15)
if keys == "TERM":
    child.terminate()
else:
    os.write(master, keys.encode().decode("unicode_escape").encode())
if read_until(lambda: child.poll() is not None, 10):
    ended = str(child.returncode)
else:
    ended = "still running"
    child.kill()
    child.wait()
read_until(lambda: False, 0.1)
with open(report, "w") as f:
    print(ended, "same modes" if termios.tcgetattr(master) == before else "other modes", sep="\n", file=f)
sys.stdout.buffer.write(out.replace(b"\r\n", b"\n"))
PY
  )"
  { read -r RC && read -r MODES; } <"$WORK/end"
}

for end in "x 0" "\\n 0" "\\x03 130" "TERM 143"; do
  name="${end% *}"
  case "$name" in x) name=a_key ;; *n) name=enter ;; *03) name=ctrl_c ;; esac
  test_start "pipes_ends_on_$name"
  pipes 0 "${end% *}"
  assert_equals "${end##* }" "$RC" "with its exit code"
  assert_contains $'<tput civis>\n<clear>\n\e[1;1H\e[31m|\e[0m' "$OUT" "after drawing"
  assert_equals $'<tput cnorm>\n<clear>' "$(tail -n 2 <<<"${OUT//$'\e[0m<'/$'\e[0m\n<'}")" "cursor and screen are restored"
  assert_equals "same modes" "$MODES" "and the terminal's modes"
done

test_start "pipes_clears_at_the_edges"
pipes 32009 x
assert_contains $'\e[3;5H\e[36m┐\e[0m<clear>\n<clear>\n<clear>\n' "$OUT" \
  "at the last row, at the last column, and now and then"

print_summary
