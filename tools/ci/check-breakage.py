#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Fail when this tree breaks what the last release gave its users (P1.33 / F5).

Compared with the newest v* tag, or --base:
  1. plugins/*/dot-plugin.toml: commands by their full spelling, their flags
     (long, short, whether they take a value), declared words and --json schema
     id, and the short names; schemas/cli/flags.json: the family's flags and
     exit codes; schemas/cli/errors.json: the error ids, which may be retired
     but not dropped, given another name or exit code, or taken up again. A
     deprecated name may go; a shortcut is deprecated first.
  2. schemas/**/*.schema.json, field by field (breakage_schema.py).
  3. What the Go packages in core/ export: signatures, fields, methods,
     constants and their values, on each system (goapi/main.go; needs go).
     The other Go modules are commands, which nothing can import.

A break made on purpose goes in tools/ci/breakage-allowed.toml, with the
release it breaks, the message printed here and the reason:

    [[break]]
    base = "v0.2.576"
    what = "core/host: Discover removed"
    reason = "replaced by Find; nothing outside this repository called it"

An entry counts against that release only, so old ones are a record and may
stay. One for the current release that matches nothing fails.

Exit 0 when nothing breaks, 1 when something does, 2 when it cannot tell.
"""

from __future__ import annotations

import argparse
import json
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
from io import BytesIO
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from breakage_schema import schema_breaks
from cli_command_table import spelling

ROOT = Path(__file__).resolve().parents[2]
GOAPI = Path(__file__).resolve().parent / "goapi" / "main.go"
ALLOWED = Path("tools/ci/breakage-allowed.toml")
TREES = ("plugins", "schemas", "core")


def git_out(repo: Path, *args: str) -> bytes:
    return subprocess.run(["git", "-C", str(repo), *args], check=True, capture_output=True).stdout


def latest_tag(repo: Path) -> str:
    return git_out(repo, "describe", "--tags", "--abbrev=0", "--match", "v*").decode().strip()


def unpack_base(repo: Path, base: str, into: Path) -> None:
    present = [t for t in TREES if git_out(repo, "ls-tree", base, "--", t)]
    with tarfile.open(fileobj=BytesIO(git_out(repo, "archive", "--format=tar", base, "--", *present))) as tar:
        tar.extractall(into, filter="data")


def built(manifest: dict) -> dict[str, dict]:
    """The commands people can run, by spelling."""
    domain = manifest.get("domain", "")
    return {spelling(domain, c): c for c in manifest.get("commands", []) if not c.get("planned")}


def flag_breaks(name: str, old: dict, new: dict) -> list[str]:
    after = {f["long"]: f for f in new.get("flags", [])}
    shorts = {f.get("short") for f in new.get("flags", [])}
    errors = []
    for flag in old.get("flags", []):
        long, short = flag["long"], flag.get("short")
        if short and short not in shorts:
            errors.append(f"'{name}' lost its flag -{short}")
        if long not in after:
            errors.append(f"'{name}' lost its flag --{long}")
        elif bool(flag.get("value")) != bool(after[long].get("value")):
            change = "no longer takes a value" if flag.get("value") else "now needs a value"
            errors.append(f"'{name}' --{long} {change}")
    return errors


def command_breaks(name: str, old: dict, new: dict | None) -> list[str]:
    if new is None:
        return [f"command '{name}' removed"]
    errors = flag_breaks(name, old, new)
    words = new.get("args", {}).get("values", [])
    errors += [f"'{name}' no longer takes '{w}'" for w in old.get("args", {}).get("values", []) if w not in words]
    if old.get("output") not in (None, new.get("output")):
        errors.append(f"'{name}' no longer prints {old['output']}")
    return errors


def alias_breaks(old: dict, new: dict) -> list[str]:
    working = {a["name"] for a in new.get("aliases", []) if a["kind"] != "removed"}
    return [f"shortcut '{a['name']}' removed, not deprecated first"
            for a in old.get("aliases", []) if a["kind"] == "shortcut" and a["name"] not in working]


def check_manifests(old: Path, new: Path) -> list[str]:
    errors: list[str] = []
    for path in sorted(old.glob("plugins/*/dot-plugin.toml")):
        rel = path.relative_to(old)
        if not (new / rel).is_file():
            errors.append(f"manifest removed: {rel}")
            continue
        before, after = (tomllib.loads((root / rel).read_text(encoding="utf-8")) for root in (old, new))
        commands = built(after)
        for name, command in built(before).items():
            errors += command_breaks(name, command, commands.get(name))
        errors += alias_breaks(before, after)
    return errors


def family(root: Path) -> set[str]:
    path = root / "schemas/cli/flags.json"
    if not path.is_file():
        return set()
    data = json.loads(path.read_text(encoding="utf-8"))
    names = {f"family flag --{f['long']}" for f in data["flags"]}
    names |= {f"family flag -{f['short']}" for f in data["flags"] if f.get("short")}
    return names | {f"exit code {c['code']}" for c in data["exit_codes"]}


def error_ids(root: Path) -> dict[str, dict]:
    path = root / "schemas/cli/errors.json"
    return {e["id"]: e for e in json.loads(path.read_text(encoding="utf-8"))["errors"]} if path.is_file() else {}


def check_error_ids(old: dict[str, dict], new: dict[str, dict]) -> list[str]:
    errors = []
    for name, before in old.items():
        after = new.get(name)
        if after is None:
            errors.append(f"error id {name} removed, not retired")
        elif after["name"] != before["name"]:
            errors.append(f"error id {name} means {after['name']}, not {before['name']}")
        elif after.get("exit") != before.get("exit"):
            errors.append(f"error id {name} exits {after.get('exit')}, not {before.get('exit')}")
        elif "retired" in before and "retired" not in after:
            errors.append(f"error id {name} was retired and is used again")
    return errors


def check_schemas(old: Path, new: Path) -> list[str]:
    errors = [f"{name} removed" for name in sorted(family(old) - family(new))]
    errors += check_error_ids(error_ids(old), error_ids(new))
    for path in sorted(old.glob("schemas/**/*.schema.json")):
        rel = path.relative_to(old)
        if not (new / rel).is_file():
            errors.append(f"schema removed: {rel}")
            continue
        before, after = (json.loads((root / rel).read_text(encoding="utf-8")) for root in (old, new))
        errors += [f"{rel}: {what}" for what in schema_breaks(before, after, rel.name)]
    return errors


def go_exports(root: Path) -> dict[str, dict[str, dict[str, str]]]:
    proc = subprocess.run(["go", "run", str(GOAPI), str(root), "core"], capture_output=True, text=True,
                          cwd=GOAPI.parent, check=False)
    if proc.returncode != 0:
        raise CannotTell(f"cannot read the Go packages: {proc.stderr.strip()}")
    return json.loads(proc.stdout)


def symbol_break(package: str, name: str, old: str, new: str | None) -> str:
    return f"{package}: {name} removed" if new is None else f"{package}: {name} changed from {old} to {new}"


def check_go(old: Path, new: Path) -> list[str]:
    if not (old / "core").is_dir():
        return []
    before, after = go_exports(old), go_exports(new)
    found: dict[str, list[str]] = {}
    for system, packages in before.items():
        for package, exports in sorted(packages.items()):
            now = after[system].get(package, {})
            for name, signature in sorted(exports.items()):
                if now.get(name) != signature:
                    found.setdefault(symbol_break(package, name, signature, now.get(name)), []).append(system)
    return [what if len(on) == len(before) else f"{what} ({', '.join(on)})" for what, on in found.items()]


class CannotTell(Exception):
    """The comparison could not be made."""


def allowed(repo: Path, base: str) -> tuple[dict[str, str], list[str]]:
    """The breaks written down for this release, and what is wrong with the list."""
    path = repo / ALLOWED
    entries = tomllib.loads(path.read_text(encoding="utf-8")).get("break", []) if path.is_file() else []
    current = {e.get("what", ""): e.get("reason", "").strip() for e in entries if e.get("base") == base}
    return current, [f"{ALLOWED}: needs a reason: {what}" for what, reason in current.items() if not reason]


def report(errors: list[str], current: dict[str, str], wrong: list[str], base: str) -> int:
    for what in [e for e in errors if e in current]:
        print(f"allowed: {what} ({current[what]})")
    problems = [e for e in errors if e not in current] + wrong
    problems += [f"{ALLOWED}: matches no break: {what}" for what in current if what not in errors]
    for problem in problems:
        print(f"breakage: {problem}", file=sys.stderr)
    if problems:
        print(f"breakage: against {base}; a break made on purpose goes in {ALLOWED}", file=sys.stderr)
        return 1
    print(f"breakage: clean against {base}")
    return 0


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--base", default=None, help="base git ref or tag (default: latest v* tag)")
    args = parser.parse_args(argv)
    if not shutil.which("go"):
        print("breakage: needs go, to read what the Go packages export", file=sys.stderr)
        return 2
    repo = args.repo.resolve()
    base = args.base or latest_tag(repo)
    with tempfile.TemporaryDirectory(prefix="breakage.") as tmp:
        old = Path(tmp)
        unpack_base(repo, base, old)
        try:
            errors = check_manifests(old, repo) + check_schemas(old, repo) + check_go(old, repo)
        except CannotTell as err:
            print(f"breakage: {err}", file=sys.stderr)
            return 2
    return report(errors, *allowed(repo, base), base)


if __name__ == "__main__":
    sys.exit(main())
