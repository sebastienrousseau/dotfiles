#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Exercise every boolean feature flag in defaults/.chezmoidata.toml (P1.34 / F60).

Single-flag mode (default, for PRs): toggles each boolean flag under
[features] away from its default and runs `chezmoi apply --dry-run
--exclude=scripts` in an isolated throwaway HOME.
Pairwise mode (--pairwise, for nightly): enables every pair of boolean flags.

Exit 0 when every combination renders cleanly, 1 otherwise.
"""

from __future__ import annotations

import argparse
import itertools
import json
import os
import subprocess
import sys
import tempfile
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def load_boolean_flags(data_file: Path) -> dict[str, bool]:
    data = tomllib.loads(data_file.read_text(encoding="utf-8"))
    features = data.get("features") or {}
    return {k: v for k, v in sorted(features.items()) if isinstance(v, bool)}


def offline_source_mirror(source_dir: Path, dst: Path) -> Path:
    """Symlink every entry in source_dir except .chezmoiexternal* so dry-runs stay offline."""
    dst.mkdir(parents=True, exist_ok=True)
    for entry in source_dir.iterdir():
        if entry.name.startswith(".chezmoiexternal"):
            continue
        (dst / entry.name).symlink_to(entry)
    return dst


def run_dry_run(source_dir: Path, overrides: dict[str, bool], home: Path) -> tuple[int, str]:
    cfg = home / "chezmoi.toml"
    cfg.write_text("", encoding="utf-8")
    env = os.environ.copy()
    env["HOME"] = str(home)
    env["XDG_CONFIG_HOME"] = str(home / ".config")
    env["XDG_CACHE_HOME"] = str(home / ".cache")
    env["XDG_DATA_HOME"] = str(home / ".local/share")
    env["XDG_STATE_HOME"] = str(home / ".local/state")
    payload = json.dumps({"features": overrides})
    proc = subprocess.run(
        [
            "chezmoi",
            "apply",
            "--dry-run",
            "--force",
            "--exclude=scripts",
            "--config",
            str(cfg),
            "-S",
            str(source_dir),
            "-D",
            str(home),
            "--override-data",
            payload,
        ],
        env=env,
        capture_output=True,
        text=True,
        check=False,
    )
    return proc.returncode, (proc.stderr or proc.stdout).strip()


def cases(flags: dict[str, bool], pairwise: bool) -> list[tuple[str, dict[str, bool]]]:
    if not pairwise:
        return [(f"{k}={str(not v).lower()}", {k: not v}) for k, v in flags.items()]
    return [
        (f"{a}=true,{b}=true", {a: True, b: True})
        for a, b in itertools.combinations(flags.keys(), 2)
    ]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--pairwise", action="store_true")
    parser.add_argument("--list", action="store_true", help="print planned cases and exit")
    args = parser.parse_args(argv)
    source_dir = args.repo / "defaults"
    flags = load_boolean_flags(source_dir / ".chezmoidata.toml")
    planned = cases(flags, args.pairwise)
    if args.list:
        for label, _ in planned:
            print(label)
        return 0
    failures = 0
    with tempfile.TemporaryDirectory(prefix="feature-matrix.") as tmp:
        mirror = offline_source_mirror(source_dir, Path(tmp) / "src")
        for idx, (label, overrides) in enumerate(planned):
            home = Path(tmp) / f"case-{idx}"
            home.mkdir(parents=True, exist_ok=True)
            rc, msg = run_dry_run(mirror, overrides, home)
            if rc != 0:
                print(f"FAIL {label}: {msg}", file=sys.stderr)
                failures += 1
    if failures:
        print(f"feature-matrix: {failures}/{len(planned)} case(s) failed", file=sys.stderr)
        return 1
    print(f"feature-matrix: {len(planned)}/{len(planned)} case(s) passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
