#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What an option brings about: seen with it, and not without it.

    option_effects.py BASH TREE WORK ROWS [--allow FILE] [--jobs N] [--show]

ROWS is proofs/vectors/options.tsv: the command, its words (@ where the
option goes, when that is not their end), the option with its value, what it is given (as in dry_runs.py, which makes the home), and a
phrase; then whether the phrase is there with the option and without it. It is
looked for in what the command says, in what it changes and in what other
programs are told; "status 1" is
how it ended, and "no X" is that X is not there. The rows are printed again with what the real command did.
"""

import concurrent.futures
import sys

import dry_runs
import read_only
import read_status


def run_row(args, base, row):
    command, words, option, given, phrase = row[:5]
    seen, shown = [], []
    for added in (option.split(), []):
        line = words.split() if "@" in words.split() else [*words.split(), "@"]
        at = line.index("@")
        code, said, made = dry_runs.run(args, base, command, [*line[:at], *added, *line[at + 1:]], given.split(", "))
        everything = " ".join([f"status {code}:", " ".join(said.split()), *made])
        there = phrase.removeprefix("no ") in everything
        seen.append("yes" if there != phrase.startswith("no ") else "no")
        shown.append(f"{code} {' '.join(said.split())[-240:]!r} {made[:5]}")
    return [*row[:5], *seen], " WITHOUT ".join(shown)


def main():
    args = read_status.arguments()
    args.entries = [*read_only.allowances(args.allow), ("*", ".local/state/dot/*/lock")]
    base = read_status.base_of(args)
    dry_runs.stand_ins(base)
    rows = [line.split("\t") for line in args.rows.read_text().splitlines()]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for cells, shown in pool.map(lambda row: run_row(args, base, row), rows):
            print("\t".join(cells))
            if args.show:
                print(f"{'|'.join(cells)}: {shown}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
