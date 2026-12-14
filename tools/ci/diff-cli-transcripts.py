#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Cross-OS differential CLI contract recorder and comparator (P1.28 / F4).

Subcommands:
  record  Run deterministic read-only dot CLI commands on this OS and write a
          normalized transcript JSON (exit code + normalized stdout/JSON keys).
  compare Compare two or more transcript JSONs and fail if any command differs
          in exit code or normalized output across operating systems.
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_CASES: list[tuple[str, list[str]]] = [
    ("version_flag", ["--version"]),
    ("version_short", ["-V"]),
    ("version_json", ["version", "--json"]),
    ("help_json", ["help", "--json"]),
    ("unknown_cmd", ["definitely-not-a-command"]),
    ("ai_unknown_verb", ["ai", "upgrade"]),
]


def resolve_bash() -> str:
    if os.name == "nt":
        candidates = [
            os.environ.get("BASH", ""),
            r"C:\Program Files\Git\bin\bash.exe",
            r"C:\Program Files\Git\usr\bin\bash.exe",
        ]
        for cand in candidates:
            if cand and "system32" not in cand.lower() and Path(cand).is_file():
                return cand
    return "bash"


def normalize_output(stdout: str, repo: Path, home: Path) -> str:
    text = stdout.replace("\r\n", "\n")
    for raw, token in (
        (str(repo), "<REPO>"),
        (repo.as_posix(), "<REPO>"),
        (str(home), "<HOME>"),
        (home.as_posix(), "<HOME>"),
    ):
        text = text.replace(raw, token)
    text = text.strip()
    try:
        parsed = json.loads(text)
        if isinstance(parsed, dict) and "source" in parsed:
            parsed["source"] = "<REPO>"
        return json.dumps(parsed, sort_keys=True)
    except Exception:
        return text


def record_one(repo: Path, label: str) -> dict:
    results: dict[str, dict] = {}
    with tempfile.TemporaryDirectory(prefix="cli-diff.") as tmp:
        home = Path(tmp)
        env = os.environ.copy()
        env.update({"HOME": str(home), "NO_COLOR": "1", "TERM": "dumb"})
        for name, argv in DEFAULT_CASES:
            proc = subprocess.run(
                [resolve_bash(), (repo / "bin/dot").as_posix(), *argv],
                env=env,
                capture_output=True,
                text=True,
                check=False,
            )
            results[name] = {
                "rc": proc.returncode,
                "stdout": normalize_output(proc.stdout, repo, home),
            }
    return {"os": label, "cases": results}


def compare_transcripts(transcripts: list[dict]) -> list[str]:
    if len(transcripts) < 2:
        return ["need at least 2 transcripts to compare"]
    ref = transcripts[0]
    ref_os = ref["os"]
    errors: list[str] = []
    for other in transcripts[1:]:
        oth_os = other["os"]
        all_cases = sorted(set(ref["cases"]) | set(other["cases"]))
        for case in all_cases:
            a = ref["cases"].get(case)
            b = other["cases"].get(case)
            if a != b:
                errors.append(
                    f"case '{case}' differs between {ref_os} ({a}) and {oth_os} ({b})"
                )
    return errors


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = parser.add_subparsers(dest="sub", required=True)

    p_rec = sub.add_parser("record")
    p_rec.add_argument("--os", required=True)
    p_rec.add_argument("--repo", type=Path, default=ROOT)
    p_rec.add_argument("--out", type=Path, required=True)

    p_cmp = sub.add_parser("compare")
    p_cmp.add_argument("files", nargs="+", type=Path)

    args = parser.parse_args(argv)
    if args.sub == "record":
        data = record_one(args.repo, args.os)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"recorded {len(data['cases'])} cases for {args.os} -> {args.out}")
        return 0
    transcripts = [json.loads(p.read_text(encoding="utf-8")) for p in args.files]
    errors = compare_transcripts(transcripts)
    for err in errors:
        print(f"differential: {err}", file=sys.stderr)
    if not errors:
        print(f"differential: {len(transcripts)} transcripts agree on all cases")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
