#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Put the question of lib/dot/ui-ask.sh as each row of consent.tsv says.

    consent_rows.py BASH UI_LIBRARY VECTORS

Prints each row with the real status and whether the terminal showed the
question. One bash answers all rows, each in a subshell whose input, output
and errors are a pseudo-terminal of its own, or not one.
"""

import os
import pty
import subprocess
import sys

# Row by row from stdin: the terminal, three yes/no for what is one, the
# variables, and the arguments of ui_confirm.
SERVER = r"""
source "$1"
while read -r tty in out err unattended ci quiet gum enter agreed preview; do
  exec 5</dev/null 6>/dev/null 7>/dev/null
  [[ $in == no ]] || exec 5<"$tty"
  [[ $out == no ]] || exec 6>"$tty"
  [[ $err == no ]] || exec 7>"$tty"
  rc=0
  (
    export DOTFILES_NONINTERACTIVE="$unattended" DOT_QUIET="$quiet" GUM_STATUS="$gum" DOTFILES_ACCESSIBILITY=0
    CI=yes
    [[ $ci == yes ]] || unset CI
    [[ $gum != - ]] || DOTFILES_ACCESSIBILITY=1
    ui_confirm "Go on?" "$enter" "$agreed" "$preview"
  ) <&5 >&6 2>&7 || rc=$?
  exec 5<&- 6>&- 7>&-
  echo "$rc"
done
"""


def question(row, terminal):
    """The line the server reads, and what the person types."""
    setting, answer = row[0].split(), row[1]
    kind, _, said = answer.partition(":")
    typed = {"typed": said + "\n", "gone": "\x04", "gum": ""}[kind]
    yes_no = [("yes" if w in setting else "no") for w in ("in", "out", "err")]
    bits = [str(int(w in setting)) for w in ("agreed", "preview")]
    line = [terminal, *yes_no, str(int("unattended" in setting)), "yes" if "ci" in setting else "no",
            str(int("quiet" in setting)), said if kind == "gum" else "-", "y" if "enter" in setting else "n", *bits]
    return " ".join(line) + "\n", typed.encode()


def shown(master):
    """What the terminal showed until now."""
    os.set_blocking(master, False)
    seen = b""
    try:
        while chunk := os.read(master, 4096):
            seen += chunk
    except OSError:
        pass
    return seen


def ask(server, row):
    master, slave = pty.openpty()
    try:
        line, typed = question(row, os.ttyname(slave))
        os.write(master, typed)
        server.stdin.write(line)
        server.stdin.flush()
        status = server.stdout.readline().strip()
        return [row[0], row[1], status, "yes" if b"Go on?" in shown(master) else "no"]
    finally:
        os.close(slave)
        os.close(master)


def main():
    bash, library, vectors = sys.argv[1:]
    server = subprocess.Popen([bash, "-c", SERVER, "_", library], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    with open(vectors, encoding="utf-8") as rows:
        for row in rows:
            print("\t".join(ask(server, row.rstrip("\n").split("\t"))))
    server.stdin.close()
    return server.wait()


if __name__ == "__main__":
    sys.exit(main())
