#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a line that somebody types comes to, in a home that holds something.

    scenes.py BASH TREE WORK ROWS [--allow FILE] [--jobs N] [--show]

ROWS is proofs/vectors/scenes.tsv: the command, its words as a shell reads
them, what is given (as in dry_runs.py, and here below), the exit status, a
phrase of what it says, and a phrase of what it changes; "nothing" is that it
changes nothing. The rows are printed again with what the real command did,
each in a home of its own.
"""

import concurrent.futures
import shlex
import sys

import dry_runs
import read_forms
import read_status

HOSTS = '[hosts.%s]\nssh = "%s"\n'
dry_runs.GIVEN |= {
    "a command of my own": {".config/dotfiles/commands/mine.sh": "echo this is mine\n"},
    "a baseline of before": {".local/state/dot/config/snapshots/baseline.json": "{}\n"},
    "a wrong sum": {},
    "a tree of its own": {},
    "no codex": {},
    "my mode": {"mine.env": "DOT_AGENT_PROFILE=audit\n"},
    "a fleet elsewhere": {"mine.toml": HOSTS % ("far", "me@far.example")},
    "a fleet with a dash": {".config/dotfiles/fleet.toml": HOSTS % ("box", "-oProxyCommand=x")},
    "a fleet with a shell in it": {".config/dotfiles/fleet.toml": HOSTS % ("box", "me@box;touch x")},
}
dry_runs.ALSO |= {
    "an editor": {"an-editor": "exit 0"},
    "a reader": {"glow": "exit 0"},
    "a quick zsh": {"zsh": "echo 12.5"},
    "the program for themes": {"dot-theme-sync": "exit 0"},
    "a drifted home": {"chezmoi": read_status.IN_STEP + """\n[ "$1" != status ] || echo ' M .zshrc'\n[ "$1" != diff ] || echo '+alias knit=purl'"""},
}


def run_row(args, base, row):
    if dry_runs.is_elsewhere(row[2]):
        return row, "on the other system"
    command, words, given = row[0], shlex.split(row[1]), row[2].split(", ")
    phrase, change = row[4:6]
    code, said, made = dry_runs.run(args, base, command, words, given)
    flat, done = " ".join(said.split()), " ".join(made)
    as_told = not made if change == "nothing" else change in done
    cells = [*row[:3], str(code), phrase if phrase in flat else "not said", change if as_told else done or "nothing", *row[6:]]
    return cells, f"{code} {flat[:150]!r} ... {flat[150:][-170:]!r} {[m[:110] for m in made[:5]]}{len(made)}"


def main():
    args = read_status.arguments()
    args.entries = dry_runs.entries(args)
    base = read_status.base_of(args)
    read_forms.stand_ins(base)
    dry_runs.stand_ins(base)
    rows = [line.split("\t") for line in args.rows.read_text().splitlines()]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for cells, shown in pool.map(lambda row: run_row(args, base, row), rows):
            print("\t".join(cells), flush=True)
            if args.show:
                print(f"{' '.join(cells[:2])} @ {cells[2]}: {shown}", file=sys.stderr, flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
