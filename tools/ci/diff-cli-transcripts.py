#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check that dot answers the same on every system (P1.28 / F4).

  record   Run the cases on this system, each in an empty home, and write
           their exit code, stdout and stderr as JSON.
  compare  Fail when a system answers differently from the first transcript,
           unless tools/ci/cli-differential-allowed.json says why it may.

The cases come from the command table, so a new command is covered the day it
is declared: --help of every domain and read command, an unknown word and an
unknown option for each domain, the versions and help, and --json of every read
command that offers it. Of JSON only the shape is compared (each field and its
type), because the values describe the machine.

Paths, versions, dates and durations are replaced by a word first.
`record --shell pwsh` runs the cases through bin/dot.ps1 instead of bash.

Runs on Python 3.10, which the oldest supported Ubuntu ships.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import tempfile
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TABLE = "lib/dot/data/commands.txt"
ALLOWED = ROOT / "tools/ci/cli-differential-allowed.json"
# Fields that hold a map of what the system has, such as the settings of its own
# firewall: which keys are there describes the machine.
MAPS = ("values",)
PARTS = ("rc", "stdout", "stderr", "json")
GENERAL = [
    [], ["--version"], ["-V"], ["version"], ["version", "--json"],
    ["--help"], ["-h"], ["help"], ["help", "--json"], ["help", "no-such-topic"],
    ["no-such-command"], ["no-such-command", "--help"], ["--no-such-option"],
    ["fleet", "status", "--json"], ["apply", "--help"], ["status", "--help"], ["cd", "--help"],
]
# An option these do not know is ignored and the report is printed, which
# describes the machine and not dot.
REPORTS = ("doctor", "fleet")
# What must not look like a difference, once paths are gone.
WORDS = (
    (re.compile(r"\d{4}-\d\d-\d\d[T ]\d\d:\d\d(?::\d\d)?(?:\.\d+)?(?:Z|[+-]\d\d:?\d\d)?"), "<TIME>"),
    (re.compile(r"\b\d{4}-\d\d-\d\d\b"), "<DATE>"),
    (re.compile(r"\b\d+(?:\.\d+)? ?(?:ms|s|seconds?)\b"), "<DURATION>"),
    (re.compile(r"\bv?\d+\.\d+\.\d+(?:[-+][\w.]+)?\b"), "<VERSION>"),
)


# -- cases -------------------------------------------------------------------
def table(repo: Path) -> Iterator[list[str]]:
    for line in (repo / TABLE).read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            yield line.split("|")


def cases(repo: Path) -> list[list[str]]:
    """Every case, as the words after `dot`."""
    rows = list(table(repo))
    domains = [r[1] for r in rows if r[0] == "dom"]
    reads = [r[1] for r in rows if r[0] == "cmd" and r[2] and r[3] == "read"]
    offers_json = {r[1] for r in rows if r[0] == "flag" and r[2] == "json"}
    found = list(GENERAL)
    for name in domains:
        found += [[name, "--help"], ["help", name], [name, "no-such-word"]]
        if name not in REPORTS:
            found.append([name, "--no-such-option"])
    found += [[*name.split(), "--help"] for name in reads]
    found += [[*name.split(), "--json"] for name in reads if name in offers_json]
    return found


# -- record ------------------------------------------------------------------
def bash() -> str:
    """Git's bash on Windows, where the bash of System32 is WSL's."""
    if os.name == "nt":
        for folder in (r"C:\Program Files\Git\bin", r"C:\Program Files\Git\usr\bin"):
            if (Path(folder) / "bash.exe").is_file():
                return str(Path(folder) / "bash.exe")
    return os.environ.get("DOT_BASH", "bash")


def entry(repo: Path, shell: str) -> list[str]:
    if shell == "pwsh":
        return ["pwsh", "-NoProfile", "-NonInteractive", "-File", str(repo / "bin/dot.ps1")]
    return [bash(), (repo / "bin/dot").as_posix()]


def spellings(path: Path) -> set[str]:
    """How a program may write this path: resolved or not, and as Git Bash does."""
    out = set()
    for form in (path, path.resolve()):
        out |= {str(form), form.as_posix()}
        if form.drive:
            out.add(f"/{form.drive[0].lower()}{form.as_posix()[2:]}")
    return out


def normalise(text: str, places: dict[str, str]) -> str:
    text = text.replace("\r\n", "\n")
    for raw in sorted(places, key=len, reverse=True):
        # A path begins and ends there: /repo is no part of top/report.v1.
        text = re.sub(rf"(?<![\w.-]){re.escape(raw)}(?![\w-])", places[raw], text)
    text = re.sub(r"<(?:REPO|HOME)>[^\s'\"]*", lambda m: m.group().replace("\\", "/"), text)
    for pattern, word in WORDS:
        text = pattern.sub(word, text)
    return "\n".join(line.rstrip() for line in text.strip().splitlines())


def shape(value: object) -> object:
    """The fields and types of a JSON value; a list is one item of each kind."""
    if isinstance(value, dict):
        return {key: shape(item) for key, item in sorted(value.items())}
    if isinstance(value, list):
        kinds: list[object] = []
        for item in map(shape, value):
            if item not in kinds:
                kinds.append(item)
        return kinds
    if value is None or isinstance(value, bool):
        return "null" if value is None else "boolean"
    return "string" if isinstance(value, str) else "number"


def environment(home: Path) -> dict[str, str]:
    """This one, without what would change the answers, and with an empty home."""
    env = {k: v for k, v in os.environ.items() if not k.startswith(("DOT", "XDG_", "CI", "GITHUB_", "CHEZMOI"))}
    for name, folder in (("CONFIG", ".config"), ("DATA", ".local/share"), ("STATE", ".local/state"),
                         ("CACHE", ".cache"), ("RUNTIME", ".run")):
        env[f"XDG_{name}_{'DIR' if name == 'RUNTIME' else 'HOME'}"] = (home / folder).as_posix()
    locale = "en_US.UTF-8" if sys.platform == "darwin" else "C.UTF-8"
    env.update(HOME=str(home), ZDOTDIR=str(home), NO_COLOR="1", TERM="dumb", LC_ALL=locale, COLUMNS="100",
               # An empty home has no safe.directory, and a container runs as another user.
               GIT_CONFIG_COUNT="1", GIT_CONFIG_KEY_0="safe.directory", GIT_CONFIG_VALUE_0="*")
    return env


def run_case(repo: Path, words: list[str], shell: str) -> dict:
    with tempfile.TemporaryDirectory(prefix="cli-diff-", ignore_cleanup_errors=True) as tmp:
        home = Path(tmp)
        places = dict.fromkeys(spellings(repo), "<REPO>") | dict.fromkeys(spellings(home), "<HOME>")
        places[f"/tmp/{home.name}"] = "<HOME>"  # Git Bash calls Windows' temporary folder /tmp
        try:
            proc = subprocess.run([*entry(repo, shell), *words], env=environment(home), cwd=repo, check=False,
                                  stdin=subprocess.DEVNULL, capture_output=True, timeout=90)
        except subprocess.TimeoutExpired:
            return {"rc": "no answer in 90 s", "stdout": "", "stderr": ""}
    out, err = (raw.decode("utf-8", "replace") for raw in (proc.stdout, proc.stderr))
    result = {"rc": proc.returncode, "stdout": normalise(out, places), "stderr": normalise(err, places)}
    if "--json" in words:
        try:
            result.update(stdout="", json=shape(json.loads(out)))
        except ValueError:
            pass  # not JSON: the text is compared
    return result


def record(repo: Path, label: str, shell: str, only: str) -> dict:
    chosen = [words for words in cases(repo) if fnmatch.fnmatch(name_of(words), only)]
    with ThreadPoolExecutor(max_workers=4) as pool:
        results = pool.map(lambda words: run_case(repo, words, shell), chosen)
        return {"os": label, "cases": {name_of(w): r for w, r in zip(chosen, results)}}


def name_of(words: list[str]) -> str:
    return " ".join(["dot", *words])


# -- compare -----------------------------------------------------------------
class Allowed:
    """The differences written down with a reason, and which were met."""

    def __init__(self, entries: list[dict]):
        self.entries = entries
        self.met: set[int] = set()

    def covers(self, case: str, system: str, part: str) -> bool:
        for i, item in enumerate(self.entries):
            if system in item["systems"] and part in item["parts"] and case in item["cases"]:
                self.met.add(i)
                return True
        return False

    def problems(self, systems: set[str]) -> list[str]:
        """Entries without a reason, and those for systems at hand that nothing needed."""
        out = [f"allowed {e['cases']} gives no reason" for e in self.entries if not e.get("reason", "").strip()]
        return out + [f"allowed {e['cases']} on {', '.join(e['systems'])} is not needed any more"
                      for i, e in enumerate(self.entries) if i not in self.met and systems & set(e["systems"])]


def is_map(*objects: dict) -> bool:
    """Objects keyed by data (one entry per installed shell), not by field:
    everything in them is an object of one and the same shape."""
    items = [item for each in objects for item in each.values()]
    return bool(items) and all(isinstance(item, dict) and same_shape(items[0], item) for item in items)


def one_kind(*objects: object) -> bool:
    """Maps whose items, whichever they are, are all alike."""
    items = [item for each in objects if isinstance(each, dict) for item in each.values()]
    return all(isinstance(each, dict) for each in objects) and all(same_shape(items[0], item) for item in items)


def same_shape(a: object, b: object) -> bool:
    """Equal, or one of them had nothing to show: null, or an empty list."""
    if a in ("null", []) or b in ("null", []):
        return True
    if isinstance(a, dict) and isinstance(b, dict):
        if is_map(a, b):
            return True
        return a.keys() == b.keys() and all(k in MAPS and one_kind(a[k], b[k]) or same_shape(a[k], b[k]) for k in a)
    if isinstance(a, list) and isinstance(b, list):
        return all(any(same_shape(x, y) for y in b) for x in a) and all(any(same_shape(x, y) for x in a) for y in b)
    return a == b


def differing_parts(a: dict, b: dict) -> list[str]:
    return [p for p in PARTS
            if a.get(p) != b.get(p) and not (p == "json" and p in a and p in b and same_shape(a[p], b[p]))]


def show(value: object) -> str:
    text = value if isinstance(value, str) else json.dumps(value)
    return "\n".join(f"      {line}" for line in text.splitlines()[:12]) or "      (nothing)"


def compare_two(first: dict, other: dict, allowed: Allowed) -> list[str]:
    errors = []
    for case in sorted(first["cases"].keys() | other["cases"].keys()):
        a, b = first["cases"].get(case), other["cases"].get(case)
        if a is None or b is None:
            errors.append(f"'{case}' was run on {(other if a is None else first)['os']} only")
            continue
        for part in differing_parts(a, b):
            if not allowed.covers(case, other["os"], part):
                errors.append(f"'{case}' {part}:\n    {first['os']}\n{show(a.get(part))}\n"
                              f"    {other['os']}\n{show(b.get(part))}")
    return errors


def compare(transcripts: list[dict], entries: list[dict]) -> list[str]:
    allowed = Allowed(entries)
    errors: list[str] = []
    for other in transcripts[1:]:
        errors += compare_two(transcripts[0], other, allowed)
    return errors + allowed.problems({t["os"] for t in transcripts})


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="sub", required=True)
    rec = sub.add_parser("record")
    rec.add_argument("--os", required=True, help="name of this system in the comparison")
    rec.add_argument("--repo", type=Path, default=ROOT)
    rec.add_argument("--shell", choices=("bash", "pwsh"), default="bash")
    rec.add_argument("--only", default="*", help="glob over the cases, for a quick look")
    rec.add_argument("--out", type=Path, required=True)
    cmp = sub.add_parser("compare")
    cmp.add_argument("transcripts", nargs="+", type=Path, help="the first is what the others must match")
    cmp.add_argument("--allowed", type=Path, default=ALLOWED)
    args = parser.parse_args(argv)

    if args.sub == "record":
        data = record(args.repo.resolve(), args.os, args.shell, args.only)
        args.out.write_text(json.dumps(data, indent=2, ensure_ascii=False), encoding="utf-8")
        print(f"cli-differential: recorded {len(data['cases'])} cases on {args.os}")
        return 0
    if len(args.transcripts) < 2:
        parser.error("compare needs at least 2 transcripts")
    transcripts = [json.loads(p.read_text(encoding="utf-8")) for p in args.transcripts]
    entries = json.loads(args.allowed.read_text(encoding="utf-8"))["allowed"] if args.allowed.is_file() else []
    errors = compare(transcripts, entries)
    for err in errors:
        print(f"differential mismatch: {err}", file=sys.stderr)
    if errors:
        print(f"cli-differential: {len(errors)} difference(s) from {transcripts[0]['os']}", file=sys.stderr)
        return 1
    print(f"cli-differential: {len(transcripts)} systems answer alike in {len(transcripts[0]['cases'])} cases")
    return 0


if __name__ == "__main__":
    sys.exit(main())
