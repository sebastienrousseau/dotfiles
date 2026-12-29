# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Which tests can tell a mutated script from the original.

A test counts for a script when it names it, or a script that sources it, and
is not declared structural (one that reads source text).
"""

from __future__ import annotations

import re
from pathlib import Path

SHEBANG_RE = re.compile(r"^#!.*\b(ba)?sh\b")


def is_shell_file(path: Path) -> bool:
    if path.suffix == ".tmpl":
        return False
    if path.suffix in (".sh", ".bash"):
        return True
    try:
        with path.open("rb") as fh:
            first = fh.readline(200).decode("utf-8", "replace")
    except OSError:
        return False
    return bool(SHEBANG_RE.match(first)) and "python" not in first


def is_distinct(name: str) -> bool:
    """Whether a script's name says which script it is without its folder:
    check-tls.sh does, setup.sh does not."""
    return "-" in name and name.endswith(".sh")


def needles_for(rel: str) -> list[str]:
    p = Path(rel)
    parts = p.parts
    out = {rel}
    if len(parts) >= 2:
        out.add("/".join(parts[-2:]))
    name = p.name
    if name.startswith("executable_"):
        deployed = name[len("executable_") :]
        out.update({f"bin/{deployed}", f"/{deployed}"})
    if len(parts) >= 2 and parts[-2] == "commands" and name.endswith(".sh"):
        cmd = name[:-3]
        out.update({f"dot {cmd}", f"cmd_{cmd}"})
    if len(parts) >= 3 and parts[0] == "plugins":
        # A bundled plugin (P2.1): its entry and the modules in its libexec/
        # are driven as `dot <domain>`, `dot-<domain>` or cmd_<module>.
        domain = parts[1]
        out.update({f"dot {domain}", f"dot-{domain}"})
        if parts[-2] == "libexec" and name.endswith(".sh"):
            out.add(f"cmd_{name[:-3]}")
    if rel == "bin/dot":
        out.add("bin/dot")
    # A name of its own, however the test builds the folder: "$BIN/executable_gbd",
    # or a table of checks that names each one alone: "needs_all check-tls.sh".
    if re.match(r"executable_|run_|cd-", name) or ".aliases." in name or is_distinct(name):
        out.add(name)
    return sorted(out)


def built_name(rel: str) -> re.Pattern[str] | None:
    """The tool of an executable_<tool>, as a word: what a test names when it
    puts the path together itself, as in "$BIN/executable_$tool"."""
    name = Path(rel).name
    if not name.startswith("executable_"):
        return None
    tool = re.escape(name.removeprefix("executable_"))
    return re.compile(rf"(?<![\w-]){tool}(?![\w-])")


def load_list(path: Path) -> list[str]:
    if not path.is_file():
        return []
    return [
        ln.split("#", 1)[0].strip()
        for ln in path.read_text().splitlines()
        if ln.split("#", 1)[0].strip()
    ]


def load_map(path: Path) -> dict[str, list[str]]:
    res: dict[str, list[str]] = {}
    for ln in load_list(path):
        key, *rest = ln.split()
        res.setdefault(key, []).extend(rest)
    return res


STRUCTURAL_MARKER_RE = re.compile(
    r"^#\s*test-kind:\s*structural\b(?:\s+except\s+(.+))?\s*$"
)


def structural_marker(text: str) -> tuple[bool, list[str]]:
    """(declared structural, sources it is still behavioural for)."""
    for ln in text.split("\n")[:30]:
        m = STRUCTURAL_MARKER_RE.match(ln.strip())
        if m:
            return True, (m.group(1) or "").split()
    return False, []


# What starts a line that loads a module: `source`, `.`, or ui.sh's loader.
LOADS = r"^\s*(?:source|\.|_ui_load_later)\s+"


FIXTURE_RE = re.compile(r"framework/(\w+_fixture\.sh)")


class TestIndex:
    def __init__(self, root: Path, extra: dict[str, list[str]]):
        self.root = root
        self.extra = extra
        self.files = sorted(
            str(p.relative_to(root))
            for p in (root / "tests").rglob("test_*.sh")
            if p.is_file() and "framework" not in p.parts and "fixtures" not in p.parts
        )
        self._text: dict[str, str] = {}

    def is_structural(self, t: str, rel: str) -> bool:
        if t.startswith("tests/structural/"):
            return True
        declared, behavioural_for = structural_marker(self.text(t))
        return declared and rel not in behavioural_for

    def text(self, t: str) -> str:
        """The test, with the *_fixture.sh files it sources: a fixture may be
        what names the script and runs it."""
        if t not in self._text:
            text = (self.root / t).read_text(encoding="utf-8", errors="replace")
            for name in sorted(set(FIXTURE_RE.findall(text))):
                fixture = self.root / "tests/framework" / name
                if fixture.is_file():
                    text += "\n" + fixture.read_text(encoding="utf-8", errors="replace")
            self._text[t] = text
        return self._text[t]

    def parents(self, rel: str) -> list[str]:
        """Scripts, the commands of bin/ too, that `source` (or `.`) rel, or have
        ui.sh's `_ui_load_later` source it on its first use, matched by its last two path
        parts, or by its basename from a script in the same directory (the
        `"$SCRIPT_DIR/module.sh"` form). A module split out of a script is
        exercised through it, so it inherits that script's tests."""
        parts = Path(rel).parts
        if len(parts) < 2:
            return []
        pat = re.compile(
            LOADS + r"[^\n#]*" + re.escape("/".join(parts[-2:])) + r"\b",
            re.MULTILINE,
        )
        sibling = re.compile(
            LOADS + r"(?:[^\n#]*/)?" + re.escape(parts[-1]) + r"\b", re.MULTILINE
        )
        here = str(Path(rel).parent)
        if not hasattr(self, "_sources"):
            self._sources = sorted(
                str(p.relative_to(self.root))
                for p in [*self.root.rglob("*.sh"), *self.root.glob("bin/*")]
                if p.is_file()
                and "tests" not in p.relative_to(self.root).parts
                and is_shell_file(p)
            )
        out = []
        for src in self._sources:
            if src == rel:
                continue
            try:
                text = (self.root / src).read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            if pat.search(text) or (
                str(Path(src).parent) == here and sibling.search(text)
            ):
                out.append(src)
        return out

    def related(self, rel: str) -> list[str]:
        needles = set(needles_for(rel))
        for parent in self.parents(rel):
            needles.update(needles_for(parent))
        out = [t for t in self.files if any(n in self.text(t) for n in needles)]
        if built := built_name(rel):
            out += [
                t
                for t in self.files
                if re.search(r"executable_\$", self.text(t))
                and built.search(self.text(t))
            ]
        out += [t for t in self.extra.get(rel, []) if (self.root / t).is_file()]
        return sorted({t for t in out if not self.is_structural(t, rel)})
