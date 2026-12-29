#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Render docs/reference/POWERSHELL_PARITY.md's table: per domain, what CI
has seen each command do on native Windows, and what it has not run there.

The commands come from the plugin manifests (lib/dot/data/commands.txt). What
ran comes from the cases tools/ci/diff-cli-transcripts.py records on a Windows
runner, through Git Bash and through bin/dot.ps1, and compares with Linux, and
from tools/ci/windows-parity.json. A command with no case is listed as not run.

    tools/docs/gen_windows_parity.py           # rewrite the table
    tools/docs/gen_windows_parity.py --check   # exit 1 when stale
    tools/docs/gen_windows_parity.py --transcripts FILE...
        # exit 1 when these Windows transcripts do not bear the table out
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGET = Path("docs/reference/POWERSHELL_PARITY.md")
FACTS = Path("tools/ci/windows-parity.json")
BEGIN = "<!-- BEGIN GENERATED: tools/docs/gen_windows_parity.py -->"
END = "<!-- END GENERATED -->"
HEAD = (
    "| Domain | Without bash | Git Bash: report | Git Bash: no report | Git Bash: `--help` only | Git Bash: no case |",
    "|---|---|---|---|---|---|",
)


def differential():
    """tools/ci/diff-cli-transcripts.py, whose name import cannot spell."""
    path = ROOT / "tools/ci/diff-cli-transcripts.py"
    spec = importlib.util.spec_from_file_location("diff_cli_transcripts", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class Table:
    """The command table, the cases that run and the facts beside them."""

    def __init__(self, root: Path):
        diff = differential()
        rows = list(diff.table(root))
        self.domains = [r[1] for r in rows if r[0] == "dom"]
        self.built = [r[1] for r in rows if r[0] == "cmd" and r[2]]
        self.short = {r[1]: r[3] for r in rows if r[0] == "alias" and r[2] == "shortcut"}
        self.cases = {diff.name_of(words)[4:] for words in diff.cases(root)}
        facts = json.loads((root / FACTS).read_text(encoding="utf-8"))
        self.no_report = facts["no_report"]
        self.native = [e["run"] for e in facts["native"] if e["exit"] == 0]

    def native_in(self, domain: str) -> list[str]:
        """What answers without bash, as typed: only `status` does, not `config status`."""
        return [run for run in self.native if self.short.get(run, run).split()[0] == domain]

    def problems(self) -> list[str]:
        """Facts about cases that do not run."""
        return [f"{FACTS}: no_report names '{c}', which has no --json case"
                for c in self.no_report if f"{c} --json" not in self.cases]


def names(commands: list[str], notes: dict[str, str]) -> str:
    """The commands of one cell, as code."""
    return ", ".join(f"`{c}`" + (f" ({notes[c]})" if c in notes else "") for c in commands) or "—"


def row(table: Table, domain: str) -> str:
    built = [c for c in table.built if c.startswith(f"{domain} ")]
    error = [c for c in built if c in table.no_report]
    report = [c for c in built if f"{c} --json" in table.cases and c not in error]
    usage = [c for c in built if f"{c} --help" in table.cases and c not in report + error]
    rest = [c for c in built if c not in report + error + usage]
    cells = [names([f"dot {run}" for run in table.native_in(domain)], {})]
    for commands in (report, error, usage, rest):
        notes = {c[len(domain) + 1:]: why for c, why in table.no_report.items() if c in commands}
        cells.append(names([c[len(domain) + 1:] for c in commands], notes))
    return f"| `{domain}` | " + " | ".join(cells) + " |"


def render(table: Table) -> str:
    note = "<!-- Do not edit: run `make generate` after changing a manifest or tools/ci/windows-parity.json. -->"
    return "\n".join([BEGIN, note, "", *HEAD, *(row(table, d) for d in table.domains), "", END])


def contradictions(table: Table, transcript: dict) -> list[str]:
    """What one Windows transcript says that the table does not."""
    out = []
    for command in table.built:
        case = transcript["cases"].get(f"dot {command} --json")
        if case is None and f"{command} --json" in table.cases:
            out.append(f"'dot {command} --json' was not run on {transcript['os']}")
        elif case is not None and ("json" in case) == (command in table.no_report):
            what = "a report" if "json" in case else f"status {case['rc']} and no report"
            out.append(f"'dot {command} --json' gave {what} on {transcript['os']}; correct no_report in {FACTS}")
    return out


def check_transcripts(table: Table, paths: list[Path]) -> list[str]:
    return [p for path in paths for p in contradictions(table, json.loads(path.read_text(encoding="utf-8")))]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when stale")
    parser.add_argument("--transcripts", nargs="+", type=Path, help="recorded on Windows")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    table = Table(args.root)
    problems = table.problems()
    doc = (args.root / TARGET).read_text(encoding="utf-8")
    block = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.DOTALL)
    fresh = block.sub(lambda _: render(table), doc, count=1)
    if args.transcripts:
        problems += check_transcripts(table, args.transcripts)
    elif not block.search(doc):
        problems.append(f"{TARGET} has no {BEGIN} ... {END} block")
    elif args.check and fresh != doc:
        problems.append(f"{TARGET} is stale; run `make generate`")
    elif not args.check and not problems:
        (args.root / TARGET).write_text(fresh, encoding="utf-8")
    for problem in problems:
        print(f"gen_windows_parity: {problem}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
