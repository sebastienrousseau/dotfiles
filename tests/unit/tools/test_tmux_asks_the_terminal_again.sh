#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
# tmux asks the terminal for its ground when the person comes back to it: a
# terminal may have turned dark without a word. The tmux is real; the terminal
# is a pseudo-terminal that counts the questions.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$SCRIPT_DIR/../../.." && pwd)}"
source "$SCRIPT_DIR/../../framework/assertions.sh"

if ! command -v tmux >/dev/null 2>&1; then
  echo "SKIP: tmux is not installed"
  echo "RESULTS:0:0:0"
  exit 0
fi

# Under /tmp: tmux's socket path must fit sun_path.
WORK="$(mktemp -d /tmp/dot-ground.XXXXXX)"
unset TMUX TMUX_PANE
trap 'tmux -S "$WORK/s" kill-server 2>/dev/null; rm -rf "${WORK:?}"' EXIT
CONFIG="$REPO_ROOT/tests/fixtures/theme-render/linux/berlin-dark/tmux.golden"

test_start "coming_back_asks_the_terminal_for_its_ground"
OUT="$(HOME="$WORK" TERM=xterm-256color python3 - "$WORK" "$CONFIG" <<'PY'
import os, pty, select, sys, time
work, config = sys.argv[1:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp("tmux", ["tmux", "-S", work + "/s", "-f", config, "new", "sleep 60"])
def heard(seconds, until=None):
    got, end = b"", time.time() + seconds
    while time.time() < end and not (until and until in got):
        if select.select([fd], [], [], 0.05)[0]:
            got += os.read(fd, 65536)
    return got
heard(10, b"\x1b[?1004h")
heard(1)
os.write(fd, b"\x1b[O")
away = heard(0.5).count(b"\x1b]11;?")
os.write(fd, b"\x1b[I")
print(away, heard(10, b"\x1b]11;?\x1b\\").count(b"\x1b]11;?\x1b\\"))
PY
)"
assert_equals "0 1" "$OUT" "not when they leave, once when they are back"

echo "RESULTS:$TESTS_RUN:$TESTS_PASSED:$TESTS_FAILED"
