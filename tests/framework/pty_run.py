#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Run a command on a pseudo-terminal, as a person at a terminal would.

    pty_run.py [--cols N] [--rows N] [--timeout S]
               [--after TEXT --send KEYS]... -- COMMAND [ARG...]

Prints what the terminal received, byte for byte, and exits with the
command's status (128 + signal when one ended it, 124 at the time limit).
KEYS are typed when TEXT has appeared since the last keys, so a test does
not depend on timing; "\\r", "\\x03" and the like are understood. A question
that a program asks the terminal (background colour, cursor place) gets no
answer, as in CI.
"""

import argparse
import fcntl
import os
import pty
import select
import signal
import struct
import sys
import termios
import time


def parse(argv):
    parser = argparse.ArgumentParser()
    parser.add_argument("--cols", type=int, default=80)
    parser.add_argument("--rows", type=int, default=24)
    parser.add_argument("--timeout", type=float, default=30)
    parser.add_argument("--after", action="append", default=[])
    parser.add_argument("--send", action="append", default=[])
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args(argv)
    if args.command[:1] == ["--"]:
        args.command = args.command[1:]
    if not args.command or len(args.after) != len(args.send):
        parser.error("give a command, and one --send for each --after")
    return args


def start(args):
    """The child's process id and the terminal's file descriptor."""
    size = struct.pack("HHHH", args.rows, args.cols, 0, 0)
    ready_r, ready_w = os.pipe()
    pid, fd = pty.fork()
    if pid == 0:
        os.close(ready_w)
        os.read(ready_r, 1)  # until the window has its size
        os.close(ready_r)
        try:
            # A test runner that starts its tests with & leaves them deaf to
            # Ctrl-C, and a shell cannot listen again; a terminal's is not.
            signal.signal(signal.SIGINT, signal.SIG_DFL)
            signal.signal(signal.SIGQUIT, signal.SIG_DFL)
            os.execvp(args.command[0], args.command)
        except OSError:
            os._exit(127)
    fcntl.ioctl(fd, termios.TIOCSWINSZ, size)
    os.close(ready_r)
    os.close(ready_w)
    return pid, fd


def read_some(fd, wait):
    """What came within `wait` seconds; None when the terminal closed."""
    if not select.select([fd], [], [], wait)[0]:
        return b""
    try:
        return os.read(fd, 65536) or None
    except OSError:  # Linux: every writer has gone
        return None


def converse(args, fd):
    """Copy the terminal to stdout and type the keys; False at the time limit."""
    keys = [
        (after.encode(), send.encode().decode("unicode_escape").encode("latin-1"))
        for after, send in zip(args.after, args.send)
    ]
    seen = b""
    end = time.monotonic() + args.timeout
    while time.monotonic() < end:
        data = read_some(fd, 0.1)
        if data is None:
            return True
        sys.stdout.buffer.write(data)
        seen += data
        if keys and keys[0][0] in seen:
            time.sleep(0.2)  # the program shows its question, then reads
            os.write(fd, keys.pop(0)[1])
            seen = b""
    return False


def main():
    args = parse(sys.argv[1:])
    pid, fd = start(args)
    in_time = converse(args, fd)
    sys.stdout.buffer.flush()
    if not in_time:
        os.kill(pid, signal.SIGKILL)
    status = os.waitpid(pid, 0)[1]
    if not in_time:
        return 124
    return os.WEXITSTATUS(status) if os.WIFEXITED(status) else 128 + os.WTERMSIG(status)


if __name__ == "__main__":
    sys.exit(main())
