#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# shellcheck disable=SC1091,SC2016
# matrix: the options it hands to cmatrix, the terminal's background it asks
# for, and the effect it draws itself where cmatrix is missing. Runs on a
# pseudo-terminal that has the terminal's answers typed in advance.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

FUNC_FILE="$REPO_ROOT/defaults/.chezmoitemplates/functions/interactive/matrix.sh"
PY3="$(command -v python3 || true)"
AWK="$(type -P awk)"
WORK="$(mktemp -d -t dot-matrix.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/native" "$WORK/host" "$WORK/stubs"
for tool in bash cat dd head stty; do
  ln -s "$(type -P "$tool")" "$WORK/host/$tool"
done
printf '#!/bin/sh\necho "$*" >"%s"\nexit "${CMATRIX_RC:-0}"\n' "$WORK/args" >"$WORK/native/cmatrix"
printf '#!/bin/sh\necho "$1" >>"%s"\n' "$WORK/sleeps" >"$WORK/stubs/sleep"
printf '#!/bin/sh\n' >"$WORK/stubs/clear"
printf '#!/bin/sh\n[ "$1" != cols ] || echo 20\n[ "$1" != lines ] || echo 10\n[ "$1" != cnorm ] || echo "<cursor back>"\n' >"$WORK/stubs/tput"
# awk: the real one, on the first $FRAMES lines, so that the effect ends.
printf '#!/bin/sh\nhead -n "$FRAMES" | "%s" "$@"\n' "$AWK" >"$WORK/stubs/awk"
chmod +x "$WORK"/native/* "$WORK"/stubs/*

# matrix ARGS...: without a terminal; sets OUT and RC.
matrix() {
  RC=0
  OUT="$(PATH="$WORK/host" bash -c 'source "$1"; shift; matrix "$@"' _ "$FUNC_FILE" "$@" 2>&1)" || RC=$?
}
# on_tty PATH TYPED ARGS...: with one, where TYPED is waiting to be read.
on_tty() {
  local path="$1" typed="$2"
  shift 2
  RC=0
  : >"$WORK/sleeps"
  OUT="$(TYPED="$typed" RUN_PATH="$path" "$PY3" - "$FUNC_FILE" "$@" <<'PY'
import os, pty, signal, sys
pid, fd = pty.fork()
if pid == 0:
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    signal.alarm(20)
    os.environ["PATH"] = os.environ["RUN_PATH"]
    os.environ.pop("COLUMNS", None)
    os.environ.pop("LINES", None)
    os.execvp("bash", ["bash", "-c", 'source "$1"; shift; matrix "$@"', "_"] + sys.argv[1:])
os.write(fd, os.environ["TYPED"].encode())
out = b""
while True:
    try:
        part = os.read(fd, 4096)
    except OSError:
        break
    if not part:
        break
    out += part
status = os.waitpid(pid, 0)[1]
sys.stdout.buffer.write(out)
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 128 + os.WTERMSIG(status))
PY
  )" || RC=$?
}

test_start "matrix_help_and_version"
matrix --help
assert_equals "0" "$RC" "--help exits 0"
assert_contains "--rainbow            Rainbow color effect" "$OUT" "and lists the options"
matrix --version
assert_contains "Matrix Effect Generator v" "$OUT" "--version prints it"
matrix --blink
assert_equals "1:Unknown option: '--blink'" "$RC:$OUT" "anything else is refused"

if [[ -z "$PY3" ]]; then
  echo "  (skip) the effect: python3 not available for a pseudo-terminal"
  print_summary
  exit
fi

test_start "matrix_options_for_cmatrix"
native="$WORK/native:$WORK/host"
while IFS='|' read -r options expected; do
  # shellcheck disable=SC2086
  on_tty "$native" "" $options
  assert_equals "0:$expected" "$RC:$(cat "$WORK/args")" "matrix $options"
done <<'EOF'
|-b -C green
--color purple --slow|-b -u 8 -C magenta
--color red --fast|-b -u 2 -C red
--color blue|-b -C blue
--color white|-b -C white
--color yellow|-b -C yellow
--rainbow|-b -r
EOF

test_start "matrix_keeps_the_terminal_background"
export CMATRIX_RC=4
on_tty "$native" $'\e]11;rgb:1111/2222/3333\e\\'
assert_equals "4" "$RC" "cmatrix's exit code is returned"
assert_contains $'\e]4;0;rgb:1111/2222/3333' "$OUT" "colour 0 becomes the background the terminal reports"
assert_contains $'\e]104;0\e\\' "$OUT" "and is reset afterwards"

test_start "matrix_draws_without_cmatrix"
export FRAMES=60
while IFS='|' read -r options code pause; do
  # shellcheck disable=SC2086
  on_tty "$WORK/stubs:$WORK/host" "x" $options
  assert_contains $'\e['"38;5;$code" "$OUT" "matrix $options draws in its colour"
  assert_contains "<cursor back>" "$OUT" "and gives the cursor back"
  assert_equals "$pause" "$(head -n 1 "$WORK/sleeps")" "at its speed"
done <<'EOF'
|46m|0.04
--color purple --slow|55m|0.08
--color red --fast|196m|0.02
--color blue|33m|0.04
--color white|15m|0.04
--color yellow|226m|0.04
--rainbow||0.04
EOF

# The effect, letter by letter: a drop shows from its second frame on, one row
# lower each time with its trail cleared; at the last row it starts again.
test_start "matrix_moves_each_drop_down"
# drawn RAINBOW: "row;column" of each letter drawn in its colour, in order of
# column and row.
drawn() {
  bash -c 'source "$1"; _matrix_draw "<c>" "$2"' _ "$FUNC_FILE" "$1" |
    LC_ALL=C sed $'s/\033\\[38;5;[0-9]*m/<rainbow>/g; s/\033\\[\\([0-9;]*\\)H/\\\n\\1/g' |
    LC_ALL=C sed -n 's/^\([0-9;]*\)<\(.*\)>.*/\1 \2/p' | sort -t ';' -k 2n -k 1n | tr '\n' ','
}
assert_equals "1;5 c,1;6 c,1;7 c,2;5 c,2;6 c," "$(printf '3 9 5 2\n3 9 6 2\n3 9 7 2\n3 9 8 2\n' | drawn 0 | tr ',' '\n' | sort | tr '\n' ',')" \
  "a row a frame, and none on the last row"
assert_equals "1;5 rainbow," "$(printf '3 9 5 2\n3 9 0 2\n' | drawn 1)" "in colours of their own with rainbow, and never in column 0"
assert_equals "" "$(printf '3 9 5 0\n3 9 5 99\n3 9 5 2\n' | drawn 0)" "a letter there is not draws nothing"

# at_prompt SHELL KEYS: matrix, typed at the prompt of an interactive shell,
# gets KEYS once it draws. Prints what the shell answers afterwards: whether
# it is the same one, and whether the terminal's modes are back.
at_prompt() {
  RUN_PATH="$WORK/plain:$WORK/host" "$PY3" - "$(type -P "$1")" "$FUNC_FILE" "$2" <<'PY'
import os, pty, select, signal, sys, time
shell, function, keys = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    signal.signal(signal.SIGPIPE, signal.SIG_DFL)
    signal.signal(signal.SIGINT, signal.SIG_DFL)  # a test run in the background ignores it
    os.environ.update(PATH=os.environ["RUN_PATH"], TERM="xterm", PS1="$ ")
    flags = ["-f", "-i"] if shell.endswith("zsh") else ["--norc", "--noprofile", "-i"]
    os.execv(shell, [shell] + flags)
seen = b""
def wait_for(text, seconds=15):
    global seen
    end = time.time() + seconds
    while time.time() < end and text not in seen:
        if select.select([fd], [], [], 0.05)[0]:
            try:
                seen += os.read(fd, 65536)
            except OSError:
                break
    return text in seen
def type_line(line):
    os.write(fd, line.encode() + b"\n")
type_line('. "%s"; modes="$(stty -g)"; echo rea""dy' % function)
wait_for(b"ready")
type_line("matrix")
print("draws" if wait_for(b"38;5;46m") else "draws nothing")
seen = b""
os.write(fd, keys.encode().decode("unicode_escape").encode())
print("cursor back" if wait_for(b"<cursor back>") else "still drawing")
type_line('echo "sh""ell $$ $([ "$modes" = "$(stty -g)" ] && echo "sa""me modes")"')
wait_for(b"shell %d" % pid)
wait_for(b"same modes", 2)
print("same shell" if b"shell %d" % pid in seen else "no shell")
print("same modes" if b"same modes" in seen else "other modes")
os.kill(pid, signal.SIGKILL)
PY
}
mkdir "$WORK/plain"
ln -s "$AWK" "$WORK/plain/awk"
ln -s "$(type -P sleep)" "$WORK/plain/sleep"
ln -s "$WORK/stubs/clear" "$WORK/stubs/tput" "$WORK/plain/"

shells=(bash)
if command -v zsh >/dev/null 2>&1; then shells+=(zsh); fi
for shell in "${shells[@]}"; do
  for keys in q Q xq '\x03'; do
    name="$keys"
    [[ "$keys" != '\x03' ]] || name=ctrl_c
    test_start "matrix_${shell}_ends_on_$name"
    assert_equals "draws
cursor back
same shell
same modes" "$(at_prompt "$shell" "$keys")" "and gives the prompt back as it was"
  done
done

print_summary
