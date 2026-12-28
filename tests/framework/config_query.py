#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Answer one question about a YAML, TOML or JSON file, for config_query.sh.

    config_query.py FILE EXPRESSION [ARGUMENT...]

EXPRESSION is Python: `d` is the parsed file, `args` the arguments and
`steps()` every step of a workflow, or of the jobs named. A list prints one
item a line, true and false in lower case, None nothing, a table as JSON.
"""

from __future__ import annotations

import json
import re
import subprocess
import sys
from pathlib import Path

RUBY = 'print JSON.generate(YAML.load(File.read(ARGV[0], encoding: "UTF-8")))'


def load_yaml(path: Path):
    """PyYAML, or the YAML of Ruby, which macOS and the CI runners have."""
    try:
        import yaml
    except ImportError:
        run = subprocess.run(
            ["ruby", "-ryaml", "-rjson", "-e", RUBY, str(path)],
            capture_output=True, text=True, check=True,
        )
        data = json.loads(run.stdout)
    else:
        data = yaml.safe_load(path.read_text(encoding="utf-8"))
    # YAML 1.1 reads the key `on` as true.
    if isinstance(data, dict):
        for key in (True, "true"):
            if key in data:
                data["on"] = data.pop(key)
    return data


def load(path: Path):
    if path.suffix in (".yml", ".yaml"):
        return load_yaml(path)
    if path.suffix in (".toml", ".lock"):
        import tomllib

        return tomllib.loads(path.read_text(encoding="utf-8"))
    return json.loads(path.read_text(encoding="utf-8"))


def steps_of(data):
    def steps(*names: str) -> list[dict]:
        jobs = data["jobs"]
        return [s for name in names or jobs for s in jobs[name].get("steps", [])]

    return steps


def shown(value) -> str:
    if value is None:
        return ""
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, (list, tuple)):
        return "\n".join(shown(item) for item in value)
    return json.dumps(value, sort_keys=True) if isinstance(value, dict) else str(value)


def main(argv: list[str]) -> int:
    path, expression, *args = argv
    data = load(Path(path))
    names = {"d": data, "args": args, "steps": steps_of(data), "json": json, "re": re}
    print(shown(eval(expression, names)))  # noqa: S307 the expression is the test's own
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
