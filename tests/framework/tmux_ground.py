#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""tmux_ground.py TMUX CONF tells|silent: the desktop turns dark, and light again,
around a real tmux with that configuration. The terminal is this file. In the pane
is a program that follows the ground as Neovim does: each time it is told of a
change it asks which colour there is now. Prints three things: how often the terminal
was asked in each of the two turns, how often in the quiet after them, and what the
program heard last in each turn. tmux 3.6 tells of a change for every answer, so a
question for each telling would never end."""

import fcntl
import os
import pathlib
import pty
import re
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import termios
import time
import tty

ASKS = re.compile(rb"\x1b\](1[01]);\?(\x07|\x1b\\)|\x1b\[>?c|\x1b\[\?2031h")
HEARS = re.compile(rb"\x1b\[\?997;[12]n|\x1b\]11;rgb:(\w+)")
GROUNDS = {True: b"1111/1111/1111", False: b"ffff/ffff/ffff"}


def follow(heard):
    """The program in the pane."""
    tty.setraw(0)
    os.write(1, b"\x1b[?2031h\x1b]11;?\x07")
    end = time.time() + 60
    while time.time() < end:
        if not select.select([0], [], [], 0.1)[0]:
            continue
        for said in HEARS.finditer(os.read(0, 4096)):
            if said[1]:
                with open(heard, "a", encoding="ascii") as out:
                    out.write("light\n" if said[1].startswith(b"f") else "dark\n")
            else:
                os.write(1, b"\x1b]11;?\x07")


class Terminal:
    def __init__(self, tmux, conf, home):
        self.home, self.dark, self.follows, self.rest = home, False, False, b""
        self.heard = home / "heard"
        self.env = {"HOME": str(home), "TMUX_TMPDIR": str(home), "PATH": os.environ["PATH"],
                    "TERM": "xterm-256color", "COLORTERM": "truecolor", "LANG": "en_US.UTF-8"}
        self.tmux = [tmux, "-L", "ground", "-f", conf]
        self.pid, self.fd = pty.fork()
        if self.pid == 0:
            program = [sys.executable, os.path.abspath(__file__), "--follow", str(self.heard)]
            os.execve(tmux, [*self.tmux, "new-session", *program], self.env)
        fcntl.ioctl(self.fd, termios.TIOCSWINSZ, struct.pack("HHHH", 40, 140, 0, 0))

    def answer(self, ask):
        if ask[1]:
            ground = GROUNDS[(ask[1] == b"11") == self.dark]
            return b"\x1b]" + ask[1] + b";rgb:" + ground + ask[2]
        if ask[0].endswith(b"2031h"):
            self.follows = True
            return b""
        return b"\x1b[>1;10;0c" if b">" in ask[0] else b"\x1b[?62;4c"

    def listen(self, seconds):
        """Answers for that long; how often the ground was asked for."""
        asked, end = 0, time.time() + seconds
        while time.time() < end:
            if not select.select([self.fd], [], [], 0.05)[0]:
                continue
            got, last = self.rest + os.read(self.fd, 65536), 0
            for ask in ASKS.finditer(got):
                asked += ask[1] == b"11"
                os.write(self.fd, self.answer(ask))
                last = ask.end()
            self.rest = got[last:][-32:]
        return asked

    def said(self):
        return self.heard.read_text("ascii").split() if self.heard.exists() else []

    def turn(self, tells):
        self.dark = not self.dark
        if tells and self.follows:
            os.write(self.fd, b"\x1b[?997;1n" if self.dark else b"\x1b[?997;2n")
        elif not tells:  # The person looked elsewhere, and comes back.
            os.write(self.fd, b"\x1b[O")
            self.listen(0.3)
            os.write(self.fd, b"\x1b[I")
        return self.listen(3), (self.said() or ["nothing"])[-1]

    def close(self):
        subprocess.run([*self.tmux, "kill-server"], env=self.env, stderr=subprocess.DEVNULL, check=False)
        os.close(self.fd)  # First: macOS ends no program whose terminal is unread.
        os.waitpid(self.pid, 0)


def main():
    if sys.argv[1] == "--follow":
        return follow(sys.argv[2])
    home = pathlib.Path(tempfile.mkdtemp(prefix="ground.", dir="/tmp"))
    terminal = Terminal(shutil.which(sys.argv[1]), sys.argv[2], home)
    try:
        for _ in range(20):
            terminal.listen(0.5)
            if terminal.said():
                break
        terminal.listen(1)
        turns = [terminal.turn(sys.argv[3] == "tells") for _ in range(2)]
        quiet = terminal.listen(2)
    finally:
        terminal.close()
        shutil.rmtree(home, ignore_errors=True)
    print(max(asked for asked, _ in turns), quiet, " ".join(heard for _, heard in turns))
    return 0


if __name__ == "__main__":
    sys.exit(main())
