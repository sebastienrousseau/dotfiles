#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""What a reading command answers in each form that it can be given.

    read_forms.py BASH TREE WORK ROWS [--allow FILE] [--jobs N] [--show]

ROWS is proofs/vectors/forms.tsv: the command, its words, what it is given
(NAME=value, or a name of GIVEN), a phrase of its answer; then whether it
succeeds, the kind of answer, whether the phrase is in it, whether the same
command without its options says something else, what it writes, and the rows
of FEATURE-MATRIX.md that it stands for. The rows are printed again with what the real command did, each in a home of its
own. read_status.py makes that home; here each program that `dot` hands a
command to says what it was handed.
"""

import concurrent.futures
import json
import pathlib
import platform
import re
import shutil
import subprocess
import sys
import tempfile
import time

import read_only
import read_status

NOW = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
HANDED = """printf '{"program": "%s", "given": "%s"}\\n' "$(basename "$0")" "$*\""""
SESSION = {"schema": "cli/agent-event.v1", "agent": "claude", "session_id": "s1", "event": "stop", "state": "done",
           "cwd": "/app", "time": NOW}
REQUEST = {"time": "2026-12-01T10:00:00Z", "model": "m1", "request_model": "m1", "tokens": {"input": 3, "output": 4}}
CARD = {"name": "own-card", "version": "9", "protocols": ["mcp"], "platforms": ["Plan9"]}
# Each name: files of the home, and what is taken away from it.
GIVEN = {
    "a changed file": ({}, {"files in step"}),
    "an old baseline": ({".cache/dotfiles/perf-baseline.json": json.dumps({"shells": {"bash": 1}})}, set()),
    "eval timings": ({".local/state/dot/shell/eval-timings.jsonl": '{"label":"atuin","ms":7,"shell":"zsh"}\n'}, set()),
    "one session": ({".local/state/dot/cli/agents/claude/s1.json": json.dumps(SESSION) + "\n"}, set()),
    "one request": ({".local/state/dot/ai/serve/usage.jsonl": json.dumps(REQUEST) + "\n"}, set()),
    "a hardener": ({".config/ai/patterns/hardener.md": "# Identity: Hardener\n"}, set()),
    "a terminal": ({}, set()),
    "an old session": ({".local/state/dot/cli/agents/claude/s1.json": json.dumps(SESSION | {"time": "2026-01-01T10:00:00Z"}) + "\n"}, set()),
    "an old history": ({".zsh_history": ": 1766000000:0;make test\n"}, set()),
    "a registry file": ({".config/dotfiles/registry.toml": 'url = "https://example.com/own.json"\n'}, set()),
}


def stand_ins(base):
    read_only.write_program(base / "fzf", "echo \"$*\"")
    read_only.write_program(base / "wasmtime", """[ "$1" = --version ] || cat >/dev/null; printf '{"verified": true, "given": "%s"}\\n' "$*\"""")
    for name in ("dot-ai", "dot-ai-proxy", "dot-mcp", "dot-policy"):
        read_only.write_program(base / name, HANDED)
    read_only.write_program(base / "dot-top", '[ "$1" = --help ] && { echo "  record show  report show  live view"; exit; }\n' + HANDED)


def prepare(home, folder, tree, given):
    """The environment of a home that has what is given."""
    read_status.home_of(home, tree)
    (home / ".local/bin/dot-policy").write_text(f"#!/bin/sh\n{HANDED}\n")
    files, gone = GIVEN.get(given, ({}, set()))
    for name, text in {"own.json": json.dumps(CARD), **files}.items():
        (home / name).parent.mkdir(parents=True, exist_ok=True)
        (home / name).write_text(text)
    env = read_only.environment(home, folder) | read_status.take_away(home, folder, gone)
    if given and given not in GIVEN:
        env |= dict(pair.replace("~", str(home)).split("=", 1) for pair in given.split())
    if given == "a registry file":
        del env["DOTFILES_REGISTRY_URL"]  # which would win over the file
    return env


def kind_of(said):
    """nothing, json (one value), lines (one value each) or text."""
    for name, parts in (("json", [said]), ("lines", said.splitlines())):
        try:
            if [json.loads(part) for part in parts]:
                return name
        except ValueError:
            pass
    return "text" if said.strip() else "nothing"


def answer(args, base, command, words, given):
    """The status, what was printed, and what changed in the home."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="form", dir=args.work))
    home, folder = work / "home", work / "bin"
    home.mkdir()
    shutil.copytree(base, folder, symlinks=True)
    env = prepare(home, folder, args.tree, given)
    before = read_only.look(home)
    call = [args.bash, str(args.tree / "bin/dot"), *command.split(), *words]
    if given == "a terminal":
        call = read_status.TERMINAL + call
    try:
        run = subprocess.run(call, cwd=home / "Code/app", env=env, input=b"one\ntwo\n", capture_output=True, timeout=60, check=False)
        code, said, fault = run.returncode, run.stdout.decode(errors="replace"), run.stderr.decode(errors="replace")
    except subprocess.TimeoutExpired:
        code, said, fault = "no end", "", ""
    # An agent that a command starts leaves what "ai ask" may leave.
    name = "ai ask" if "--ai" in words else command
    made = read_only.without_parents(sorted(read_only.changes(before, read_only.look(home))), args.always, name)
    shutil.rmtree(work)
    return code, said, fault, written([change for change in made if not read_only.allowed_by(args.always, name, change)])


def written(made):
    """The files among the changes, less each folder that only leads to one."""
    lasting = [c for c in made if not any(other != c and other[2:].startswith(c[2:] + "/") for other in made)]
    named = {re.sub(r"\d{8}[T_]\d{6}Z?", "TIME", c.replace(platform.node(), "HOST")) for c in lasting}
    return sorted(re.sub(r"[0-9a-f]{32}", "HASH", c) for c in named)


def without_options(words):
    first = next((at for at, word in enumerate(words) if word.startswith("-")), len(words))
    return words[:first]


def run_row(args, base, row):
    command, text, given, phrase = row[:4]
    words = text.split()
    code, said, fault, made = answer(args, base, command, words, given)
    seen = phrase in " ".join((said + fault).split())
    other = "-"
    if row[7] != "-":
        _, plain, plain_fault, _ = answer(args, base, command, without_options(words), given)
        same = kind_of(plain) == kind_of(said) and phrase in " ".join((plain + plain_fault).split())
        other = "no" if same else "yes"
    cells = [*row[:4], "yes" if code == 0 else "no", kind_of(said), "yes" if seen else "no", other, ", ".join(made), *row[9:]]
    return cells, f"{code} OUT {' '.join(said.split())[:300]!r} ERR {' '.join(fault.split())[:200]!r}"


def main():
    args = read_status.arguments()
    # Only what every command may leave; what a form writes is in its row.
    args.always = [entry for entry in read_only.allowances(args.allow) if entry[0] in ("*", "ai ask")]
    base = read_status.base_of(args)
    stand_ins(base)
    rows = [line.split("\t") for line in args.rows.read_text().splitlines()]
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        for cells, shown in pool.map(lambda row: run_row(args, base, row), rows):
            print("\t".join(cells))
            if args.show:
                print(f"{'|'.join(cells)}: {shown}", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main())
