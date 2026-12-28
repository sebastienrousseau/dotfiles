#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Detect breaking CLI, schema, and exported Go API removals against a base tag (P1.33 / F5).

Checks:
  1. plugins/*/dot-plugin.toml: every non-planned command present at <base>
     must still exist (or be listed as deprecated) in the target tree.
  2. schemas/cli/*.schema.json: every schema present at <base> must still
     exist, keeping all previously defined top-level properties and enum values.
  3. Exported Go types/functions in non-test .go files under core/ and
     defaults/dot_local/share/dot-*/ must not be silently removed.

Exit 0 when no breaking removals are found, 1 otherwise.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import tomllib
from collections.abc import Callable
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
GO_EXPORT_RE = re.compile(
    r"^(?:func\s+(?:\([^)]*\)\s+)?([A-Z][A-Za-z0-9_]*)\s*\(|type\s+([A-Z][A-Za-z0-9_]*)\b)",
    re.M,
)


def git_out(repo: Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def latest_tag(repo: Path) -> str:
    return git_out(repo, "describe", "--tags", "--abbrev=0", "--match", "v*").strip()


def list_base_files(repo: Path, base: str, prefix: str) -> list[str]:
    out = git_out(repo, "ls-tree", "-r", "--name-only", base, "--", prefix)
    return [ln for ln in out.splitlines() if ln]


def read_base_file(repo: Path, base: str, rel: str) -> str:
    return git_out(repo, "show", f"{base}:{rel}")


def manifest_commands(text: str) -> set[str]:
    data = tomllib.loads(text)
    cmds: set[str] = set()
    for item in data.get("commands", []):
        if item.get("planned"):
            continue
        name = item.get("name") or item.get("verb")
        if name:
            cmds.add(str(name))
        for alias in item.get("aliases", []):
            cmds.add(str(alias))
    for dep in data.get("deprecated", []):
        name = dep.get("name") if isinstance(dep, dict) else dep
        if name:
            cmds.add(str(name))
    return cmds


def check_manifests(repo: Path, base: str) -> list[str]:
    errors: list[str] = []
    for rel in list_base_files(repo, base, "plugins"):
        if not rel.endswith("/dot-plugin.toml"):
            continue
        base_cmds = manifest_commands(read_base_file(repo, base, rel))
        cur_path = repo / rel
        if not cur_path.is_file():
            errors.append(f"manifest removed: {rel}")
            continue
        cur_cmds = manifest_commands(cur_path.read_text(encoding="utf-8"))
        for removed in sorted(base_cmds - cur_cmds):
            errors.append(f"{rel}: command '{removed}' removed without deprecation")
    return errors


def check_schemas(repo: Path, base: str) -> list[str]:
    errors: list[str] = []
    for rel in list_base_files(repo, base, "schemas/cli"):
        if not rel.endswith(".schema.json"):
            continue
        base_schema = json.loads(read_base_file(repo, base, rel))
        cur_path = repo / rel
        if not cur_path.is_file():
            errors.append(f"schema removed: {rel}")
            continue
        cur_schema = json.loads(cur_path.read_text(encoding="utf-8"))
        base_props = base_schema.get("properties") or {}
        cur_props = cur_schema.get("properties") or {}
        for prop, spec in sorted(base_props.items()):
            if prop not in cur_props:
                errors.append(f"{rel}: property '{prop}' removed")
                continue
            if isinstance(spec, dict) and "enum" in spec:
                cur_enum = set(cur_props[prop].get("enum") or [])
                for val in spec["enum"]:
                    if val not in cur_enum:
                        errors.append(f"{rel}: property '{prop}' dropped enum value '{val}'")
    return errors


def go_exports(text: str) -> set[str]:
    return {m.group(1) or m.group(2) for m in GO_EXPORT_RE.finditer(text)}


def is_api_file(rel: str) -> bool:
    """A Go file whose exports others can use: core/ and the dot-* helpers."""
    if not rel.endswith(".go") or rel.endswith("_test.go"):
        return False
    return rel.startswith("core/") or "/dot-" in rel


def package_exports(files: list[str], read: Callable[[str], str]) -> dict[str, set[str]]:
    """The exported names of each Go package (a folder) among the files."""
    packages: dict[str, set[str]] = {}
    for rel in filter(is_api_file, files):
        packages.setdefault(rel.rpartition("/")[0], set()).update(go_exports(read(rel)))
    return packages


def check_go_exports(repo: Path, base: str) -> list[str]:
    """Names that left their package; moving one to another file breaks nobody."""
    errors: list[str] = []
    for prefix in ("core", "defaults/dot_local/share"):
        before = package_exports(
            list_base_files(repo, base, prefix), lambda rel: read_base_file(repo, base, rel)
        )
        files = [str(p.relative_to(repo)) for p in (repo / prefix).rglob("*.go")]
        after = package_exports(files, lambda rel: (repo / rel).read_text(encoding="utf-8"))
        for package, names in sorted(before.items()):
            for name in sorted(names - after.get(package, set())):
                errors.append(f"{package}: exported Go symbol '{name}' removed")
    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--base", default=None, help="base git ref or tag (default: latest v* tag)")
    args = parser.parse_args(argv)
    base = args.base or latest_tag(args.repo)
    errors = (
        check_manifests(args.repo, base)
        + check_schemas(args.repo, base)
        + check_go_exports(args.repo, base)
    )
    for err in errors:
        print(f"breakage: {err}", file=sys.stderr)
    if not errors:
        print(f"breakage: clean against {base}")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
