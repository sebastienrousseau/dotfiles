#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Write the reference of every setting, option and installed file.

docs/settings.toml says what each variable, configuration key and installed
file is for. Defaults, readers and options come from the code itself. The
script fails when the code and the register disagree: a DOT_* or DOTFILES_*
variable the code reads that is not registered, a registered one that nothing
reads, another default, a key without a line, or an installed file that no
line covers. A feature flag whose line says "Not read" must have no reader.

    tools/docs/gen_settings.py             # rewrite the tables
    tools/docs/gen_settings.py --check     # exit 1 when stale or incomplete
    tools/docs/gen_settings.py --coverage  # "<kind> <documented> <all>", for
                                           # scripts/qa/docs-coverage.sh
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
REGISTER = "docs/settings.toml"
KEYS = "defaults/.chezmoidata.toml"
COMMANDS = "lib/dot/data/commands.txt"
REFERENCE = "docs/manual/03-reference/"
PAGES = {
    "variables": REFERENCE + "03-environment.md",
    "keys": REFERENCE + "02-config-files.md",
    "files": REFERENCE + "07-installed-files.md",
    "options": REFERENCE + "08-options.md",
}
BEGIN = "<!-- BEGIN GENERATED: tools/docs/gen_settings.py -->"
END = "<!-- END GENERATED -->"
SCRIPTS = "docs/reference/SCRIPTS.md"  # says what each command of .local/bin does
BIN = ".local/bin/"
COUNTED = PAGES | {"scripts": SCRIPTS}

# --- The code that reads variables -----------------------------------------
CODE = re.compile(
    r"(?:lib|plugins|scripts|bin|install|install\.sh|defaults|share|tools|benches"
    r"|core|GNUmakefile|Makefile)(?:/|$)"
)
NOT_CODE = re.compile(
    r"\.(?:md|toml|lock|json|tsv)$|_test\.go$|/testdata/|/tests(?:/.*)?\.rs$|^defaults/Code/"
    r"|^tools/docs/gen_settings\.py$"
)
NAME = r"((?:DOT|DOTFILES)_[A-Z0-9_]*[A-Z0-9])"
COMMENT = re.compile(r"\s*(?:#|//|--)(?!\{)")
READS = [
    re.compile(r"\$\{?(?:env:)?[!#]?" + NAME),
    re.compile(
        r"(?:Getenv|LookupEnv|environ(?:\.get)?|getenv|ENV|env)\W{1,3}\"?" + NAME
    ),
]
QUOTED = re.compile(r'"' + NAME + r'"')
QUOTING = (".go", ".rs", ".py", ".ps1", ".psm1", ".nu", ".lua")
PYTHON_DEFAULT = re.compile(r'"' + NAME + r'",\s*"([^"]*)"')

# Who reads a variable, by the first pattern its file matches.
AREAS = [
    (r"install\.sh$|install/|defaults/run_|lib/dot/(?:install-go|verified)", "installer"),
    (r"(?:bin/dot-theme|lib/dot/theme|scripts/theme)", "`dot theme`"),
    (r"plugins/([a-z]+)/", r"`dot \1`"),
    (r"defaults/dot_local/bin/executable_([\w.-]+)", r"`\1`"),
    (r"defaults/dot_local/share/([\w-]+)/", r"`\1`"),
    (r"defaults/", "shells"),
    (r"scripts/security/", "`dot security`"),
    (r"scripts/diagnostics/", "`dot doctor`"),
    (r"scripts/ops/", "`dot config`"),
    (r"scripts/tuning/", "`dot system`"),
    (r"(?:bin|lib|scripts/dot)/|scripts/tools/log-rotate", "`dot`"),
    (r"scripts/tools/", "shells"),
    (r"", "development"),
]


def tracked(root: Path) -> list[str]:
    """Every file of the tree: git's list, or the folder's outside a clone."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "--cached", "--others", "--exclude-standard"],
        capture_output=True, text=True, check=False,
    )
    if out.returncode == 0 and out.stdout:
        return sorted(f for f in out.stdout.splitlines() if (root / f).is_file())
    return sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file())


def shell_defaults(line: str) -> list[tuple[str, str]]:
    """[(variable, default)] of each ${NAME:-default} and ${NAME:=default}."""
    found = []
    for m in re.finditer(r"\$\{" + NAME + r":?[-=]", line):
        depth, i = 1, m.end()
        while i < len(line) and depth:
            depth += {"{": 1, "}": -1}.get(line[i], 0)
            i += 1
        if not depth:
            found.append((m[1], line[m.end() : i - 1]))
    return found


def plain(value: str) -> str | None:
    """A default as a page shows it; None for one only the code can tell."""
    value = value.strip("\"'").replace("\\$", "$")
    value = re.sub(r"\$\{XDG_\w+_HOME:-\$HOME/([^}]*)\}", r"~/\1", value)
    value = value.replace("$HOME", "~")
    return None if re.search(r"[$`]|\{\{", value) else value


class Code:
    """What the code reads: readers and the plain defaults of each variable."""

    def __init__(self, root: Path, files: list[str]) -> None:
        self.readers: dict[str, set[str]] = {}
        self.defaults: dict[str, set[str | None]] = {}
        for name in files:
            if CODE.match(name) and not NOT_CODE.search(name):
                self.scan(name, (root / name).read_text("utf-8", "replace"))

    def scan(self, name: str, text: str) -> None:
        patterns = READS + ([QUOTED] if name.endswith(QUOTING) else [])
        for line in text.splitlines():
            if "DOT" not in line or COMMENT.match(line):
                continue
            for pattern in patterns:
                for found in pattern.findall(line):
                    self.readers.setdefault(found, set()).add(name)
            for found, value in shell_defaults(line) + PYTHON_DEFAULT.findall(line):
                self.defaults.setdefault(found, set()).add(plain(value))

    def areas(self, variable: str) -> str:
        names = set()
        for reader in self.readers.get(variable, ()):
            for pattern, area in AREAS:
                m = re.match(pattern, reader)
                if m:
                    names.add(m.expand(area))
                    break
        if "`dot`" in names and len(names) > 3:
            return "`dot` and others"
        return ", ".join(sorted(names, key=lambda n: (n.strip("`"), n)))


# --- What an apply installs -------------------------------------------------
ATTRIBUTE = re.compile(
    r"^(?:(?:encrypted|private|readonly|empty|executable|create|modify|exact|symlink)_)+"
)


def installed(files: list[str]) -> list[str]:
    """The path in the home folder of every file under defaults/ (chezmoi's
    source names: dot_, private_, .tmpl and so on)."""
    paths = []
    for name in files:
        parts = name.split("/")[1:]
        if not name.startswith("defaults/") or name == "defaults/README.md":
            continue
        if any(re.match(r"\.|run_|(?:private_)?remove_", p) for p in parts):
            continue
        parts = [ATTRIBUTE.sub("", p) for p in parts]
        parts = [re.sub(r"^literal_", "", re.sub(r"^dot_", ".", p)) for p in parts]
        paths.append("/".join(parts).removesuffix(".tmpl"))
    return paths


def covering(path: str, register: dict[str, str]) -> str | None:
    """The longest line of [files] that covers path."""
    lines = [r for r in register if path == r or (r.endswith("/") and path.startswith(r))]
    return max(lines, key=len, default=None)


# --- Configuration keys -----------------------------------------------------
def leaves(table: dict, prefix: str = "") -> list[tuple[str, object]]:
    found = []
    for key, value in table.items():
        if isinstance(value, dict):
            found += leaves(value, f"{prefix}{key}.")
        else:
            found.append((prefix + key, value))
    return found


def flags_read(root: Path, files: list[str]) -> dict[str, str]:
    """{features.NAME: a template that reads it}."""
    found: dict[str, str] = {}
    for name in files:
        if name.startswith("defaults/") and not name.endswith((".md", ".toml")):
            text = re.sub(r"\{\{-?\s*/\*.*?\*/", "", (root / name).read_text("utf-8", "replace"), flags=re.DOTALL)
            for line in text.splitlines():
                if "{{" in line:
                    found |= {flag: name for flag in re.findall(r"\.(features\.\w+)", line)}
    return found


def key_line(key: str, register: dict[str, str]) -> str | None:
    """The line of [keys] for key: its own, or its table's."""
    while key:
        if key in register:
            return key
        key = key.rpartition(".")[0]
    return None


def key_default(line: str, data: dict) -> str:
    value: object = data
    for part in line.split("."):
        value = value[part]
    if isinstance(value, dict):
        return "one for each"
    if isinstance(value, bool):
        return f"`{str(value).lower()}`"
    return f"`{value}`" if value != "" else "empty"


# --- Rows and problems ------------------------------------------------------
class Settings:
    def __init__(self, root: Path) -> None:
        self.register = tomllib.loads((root / REGISTER).read_text())
        self.data = tomllib.loads((root / KEYS).read_text())
        files = tracked(root)
        self.code = Code(root, files)
        self.installed = installed(files)
        self.flags = flags_read(root, files)
        self.options = [
            line.split("|")[1:]
            for line in (root / COMMANDS).read_text().splitlines()
            if line.startswith("flag|")
        ]
        self.public = {
            name: row for group in self.register["variables"].values() for name, row in group.items()
        }
        self.internal = {n for names in self.register["internal"].values() for n in names}

    def variable_problems(self) -> list[str]:
        known, read = set(self.public) | self.internal, set(self.code.readers)
        found = [
            f"{name} is read by {min(self.code.readers[name])} but is not in {REGISTER}"
            for name in sorted(read - known)
        ]
        found += [f"{name} is in {REGISTER}, but no code reads it" for name in sorted(known - read)]
        found += [
            f"{name} is both a setting and internal in {REGISTER}"
            for name in sorted(set(self.public) & self.internal)
        ]
        return found + self.default_problems()

    def default_problems(self) -> list[str]:
        found = []
        for name, (default, _) in self.public.items():
            values = {v for v in self.code.defaults.get(name, ()) if v is not None}
            if "" in values:
                values |= {"unset", "0"}
            if values and not default.startswith("(") and default not in values:
                shown = ", ".join(sorted(v for v in values if v))
                found.append(f"{name}: {REGISTER} says {default}, the code says {shown}")
        return found

    def key_problems(self) -> list[str]:
        register, used = self.register["keys"], set()
        found = []
        for key, _ in leaves(self.data):
            line = key_line(key, register)
            used.add(line)
            if line is None:
                found.append(f"{key} is a key of {KEYS} but is not in {REGISTER}")
        found += [
            f"{line} is read by {self.flags[line]}, but {REGISTER} says it is not"
            for line, does in register.items()
            if does.startswith("Not read") and line in self.flags
        ]
        return found + [
            f"{line} is in {REGISTER}, but {KEYS} has no such key" for line in register if line not in used
        ]

    def file_problems(self) -> list[str]:
        register, used = self.register["files"], set()
        found = []
        for path in self.installed:
            line = covering(path, register)
            used.add(line)
            if line is None:
                found.append(f"~/{path} is installed but no line of {REGISTER} covers it")
        return found + [
            f"{line} is in {REGISTER}, but nothing is installed there" for line in register if line not in used
        ]

    def problems(self) -> list[str]:
        return self.variable_problems() + self.key_problems() + self.file_problems()

    # The four tables.
    def variables_table(self) -> list[str]:
        rows = []
        for group, names in self.register["variables"].items():
            rows += [f"### {group}", "", "| Variable | Default | What it does | Read by |", "|:---|:---|:---|:---|"]
            for name, (default, does) in names.items():
                shown = default[1:-1] if default.startswith("(") else default
                shown = shown if default.startswith("(") or default == "unset" else f"`{default}`"
                rows.append(f"| `{name}` | {shown} | {does} | {self.code.areas(name)} |")
            rows.append("")
        rows += ["### Not settings", "", "The code also uses these names. Setting them yourself does nothing useful.", ""]
        rows += ["| Why | Names |", "|:---|:---|"]
        for reason, names in self.register["internal"].items():
            rows.append(f"| {reason[0].upper()}{reason[1:]} | {', '.join(f'`{n}`' for n in names)} |")
        return rows

    def keys_table(self) -> list[str]:
        rows = ["| Key | Default | What it does |", "|:---|:---|:---|"]
        for line, does in self.register["keys"].items():
            rows.append(f"| `{line}` | {key_default(line, self.data)} | {does} |")
        return rows

    def files_table(self) -> list[str]:
        rows = ["| In your home folder | What it is |", "|:---|:---|"]
        for path, what in sorted(self.register["files"].items(), key=lambda r: r[0].lower()):
            if not what.startswith("(not installed)"):
                rows.append(f"| `~/{path}` | {what} |")
        return rows

    def options_table(self) -> list[str]:
        rows = ["| Command | Option | What it does |", "|:---|:---|:---|"]
        for command, long, short, value, summary in self.options:
            option = f"`--{long}" + (f" <{value.strip('<>')}>`" if value else "`")
            option += f", `-{short}`" if short else ""
            rows.append(f"| `dot {command}` | {option} | {summary.replace('|', '/')} |")
        return rows

    def coverage(self, root: Path) -> list[tuple[str, int, int, list[str]]]:
        """(kind, documented, all, missing), counted on the pages themselves."""
        pages = {kind: (root / page).read_text() for kind, page in COUNTED.items()}
        keys = [key for key, _ in leaves(self.data)]
        wanted = {
            "variables": [(n, f"`{n}`") for n in sorted(self.code.readers)],
            "options": [(f"dot {o[0]} --{o[1]}", f"| `dot {o[0]}` | `--{o[1]}") for o in self.options],
            "keys": [(k, f"| `{key_line(k, self.register['keys'])}` |") for k in keys],
            "files": [
                (f"~/{p}", f"| `~/{line}` |")
                for p in self.installed
                if not p.startswith(BIN)
                and not self.register["files"].get(line := covering(p, self.register["files"]), "").startswith("(")
            ],
            "scripts": [(Path(p).name, f"| `{Path(p).name}` |") for p in self.installed if p.startswith(BIN)],
        }
        counts = []
        for kind, items in wanted.items():
            missing = [name for name, needle in items if needle not in pages[kind]]
            counts.append((kind, len(items) - len(missing), len(items), missing))
        return counts


def fresh(root: Path, settings: Settings) -> dict[str, tuple[str, str]]:
    """page: (its text now, its text with the table of today)."""
    pages = {}
    block = re.compile(re.escape(BEGIN) + r".*?" + re.escape(END), re.DOTALL)
    for kind, page in PAGES.items():
        now = (root / page).read_text()
        if not block.search(now):
            sys.exit(f"gen_settings: {page} has no {BEGIN} ... {END} block")
        note = f"<!-- Do not edit: change {REGISTER} or the code, then run `make generate`. -->"
        table = "\n".join([BEGIN, note, "", *getattr(settings, f"{kind}_table")(), "", END])
        pages[page] = (now, block.sub(lambda _, new=table: new, now, count=1))
    return pages


def print_coverage(root: Path, settings: Settings) -> int:
    for kind, documented, total, missing in settings.coverage(root):
        print(kind, documented, total)
        for name in missing:
            print(f"Missing documentation: {name} in {Path(COUNTED[kind]).name}", file=sys.stderr)
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when stale")
    parser.add_argument("--coverage", action="store_true", help="count what is documented")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    settings = Settings(args.root)
    if args.coverage:
        return print_coverage(args.root, settings)
    problems = settings.problems()
    for page, (now, new) in fresh(args.root, settings).items():
        if now == new:
            continue
        if args.check:
            problems.append(f"{page} is stale; run `make generate`")
        elif not problems:
            (args.root / page).write_text(new)
    for problem in problems:
        print(f"gen_settings: {problem}", file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
