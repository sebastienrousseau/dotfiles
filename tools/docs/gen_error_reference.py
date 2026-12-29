#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Render docs/reference/ERRORS.md from schemas/cli/errors.json.

Fails when an id is listed twice, when bin/, lib/dot/, plugins/ or the
PowerShell module print one that is not listed or was retired, and when a
listed one is printed nowhere. That a released id is never dropped or given
another meaning is tools/ci/check-breakage.py's to check.

    tools/docs/gen_error_reference.py           # rewrite the page
    tools/docs/gen_error_reference.py --check   # exit 1 when stale or wrong
"""

from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = Path("schemas/cli/errors.json")
TARGET = Path("docs/reference/ERRORS.md")
PRINTED_IN = ("bin", "lib/dot", "plugins", "scripts/dot/powershell")
ID = re.compile(rb"\bdot\.[a-z]+\.E\d{4}\b")
PAGE = """---
render_with_liquid: false
title: "Error ids"
description: "The errors dot raises centrally, each with an id that scripts can rely on."
---

<!-- Generated from schemas/cli/errors.json by tools/docs/gen_error_reference.py. Do not edit. -->

# Error ids

`dot` ends the first line of these errors with an id in square brackets, on
standard error, with or without `--json`:

```text
dot: unknown option '--jsno' for 'dot tool list'; run 'dot help tool list' [dot.cli.E0004]
```

The words of a message may change; its id, what the id means and its exit code
do not. An id that goes out of use is listed as retired and never given to
another error. In a script:

```bash
if ! err="$(dot system update 2>&1 >/dev/null)"; then
  case "$err" in
    *"[dot.cli.E0006]"*) echo "another dot is running" ;;
    *) printf '%s\\n' "$err" ;;
  esac
fi
```

These are the errors raised in one place for every command: names, options,
usage, locks, missing programs and verified downloads. Errors that belong to
one command have no id; for those, use the exit code.

| Id | Name | Exit code | Meaning | What to do |
|---|---|---|---|---|
"""


def printed(root: Path) -> dict[str, str]:
    """Each id the code prints, with a file that prints it."""
    found: dict[str, str] = {}
    for folder in PRINTED_IN:
        for path in sorted((root / folder).rglob("*")):
            if path.is_file() and not path.is_symlink():
                for name in ID.findall(path.read_bytes()):
                    found.setdefault(name.decode(), str(path.relative_to(root)))
    return found


def problems(errors: list[dict], code: dict[str, str]) -> list[str]:
    ids = [e["id"] for e in errors]
    retired = {e["id"] for e in errors if "retired" in e}
    out = [f"{SOURCE} lists {name} twice" for name in sorted({i for i in ids if ids.count(i) > 1})]
    out += [f"{path} prints {name}, which {SOURCE} does not list" for name, path in code.items() if name not in ids]
    out += [f"{path} prints {name}, which was retired" for name, path in code.items() if name in retired]
    return out + [f"nothing prints {name}; give it \"retired\": \"<version>\" in {SOURCE}"
                  for name in ids if name not in code and name not in retired]


def row(error: dict) -> str:
    exits = f"{error['exit']}" if "exit" in error else "the command's own"
    fix = f"Retired in {error['retired']}." if "retired" in error else error["fix"]
    return f"| `{error['id']}` | {error['name']} | {exits} | {error['meaning']} | {fix} |"


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when stale")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    errors = json.loads((args.root / SOURCE).read_text(encoding="utf-8"))["errors"]
    found = problems(errors, printed(args.root))
    fresh = PAGE + "\n".join(map(row, errors)) + "\n"
    target = args.root / TARGET
    if args.check and (not target.is_file() or target.read_text(encoding="utf-8") != fresh):
        found.append(f"{TARGET} is stale; run `make generate`")
    elif not args.check and not found:
        target.write_text(fresh, encoding="utf-8")
    for problem in found:
        print(f"gen_error_reference: {problem}", file=sys.stderr)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
