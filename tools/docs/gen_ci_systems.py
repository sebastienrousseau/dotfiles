#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Render the table of the systems CI runs on, from the workflows.

The support pages once said by hand that Debian, Fedora, Arch and WSL2 had no
CI, long after jobs for them were added. Each row is a system a job of the
workflows below runs on: a hosted runner, or a container image. A runner this
file does not know fails, so a new one cannot be left out.

    tools/docs/gen_ci_systems.py           # rewrite the table
    tools/docs/gen_ci_systems.py --check   # exit 1 when a page is stale
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PAGES = (Path("docs/reference/SUPPORT_MATRIX.md"), Path("docs/manual/05-appendices/A-platform-matrix.md"))
BEGIN = "<!-- BEGIN GENERATED: tools/docs/gen_ci_systems.py -->"
END = "<!-- END GENERATED -->"
# The workflows that run the product; the others lint, publish or report.
TESTS = ("ci", "ci-enforced", "cross-platform-test", "reliability-gate", "core-contracts", "nightly",
         "devcontainer-prebuild")
INSTALLS = ("install-routes", "drill-newcomer", "release-build", "release-install-smoke")
ARM, INTEL = "aarch64", "x86_64"
RUNNERS = {
    "ubuntu-latest": ("Ubuntu 24.04", INTEL), "ubuntu-24.04": ("Ubuntu 24.04", INTEL),
    "ubuntu-26.04": ("Ubuntu 26.04", INTEL), "ubuntu-24.04-arm": ("Ubuntu 24.04", ARM),
    "macos-latest": ("macOS 26", ARM), "macos-15": ("macOS 15", ARM), "macos-15-intel": ("macOS 15", INTEL),
    "windows-latest": ("Windows Server", INTEL), "windows-11-arm": ("Windows 11", ARM),
}
IMAGES = {"ubuntu": "Ubuntu", "debian": "Debian", "fedora": "Fedora", "almalinux": "AlmaLinux", "alpine": "Alpine"}
RUNNER = re.compile(r"^\s*(?:- \{.*?|- )?(?:runs-on|os|runner): (\[[^\]]*\]|[^\s#}]+)", re.M)
IMAGE = re.compile(r"\b(ubuntu|debian|fedora|almalinux|alpine):([\d.]+)@sha256:|\b(archlinux):[\w-]+@sha256:")


def systems(text: str) -> set[tuple[str, str]]:
    """The (system, architecture) pairs the jobs of one workflow run on."""
    text = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
    found = set()
    for value in RUNNER.findall(text):
        for label in value.strip("[]").split(","):
            if "${{" not in label:
                found.add(RUNNERS[label.strip()])
    for name, version, arch in IMAGE.findall(text):
        found.add(("Arch Linux", INTEL) if arch else (f"{IMAGES[name]} {version}", INTEL))
    if re.search(r"wsl\.exe --import", text):
        found.add(("WSL2 (Ubuntu 24.04)", INTEL))
    return found


def table(root: Path) -> str:
    where: dict[tuple[str, str], dict[str, list[str]]] = {}
    for column, names in (("tests", TESTS), ("installs", INSTALLS)):
        for name in names:
            for system in systems((root / ".github/workflows" / f"{name}.yml").read_text(encoding="utf-8")):
                where.setdefault(system, {"tests": [], "installs": []})[column].append(f"`{name}.yml`")
    rows = [f"| {system} | {arch} | {', '.join(use['tests']) or 'None'} | {', '.join(use['installs']) or 'None'} |"
            for (system, arch), use in sorted(where.items())]
    head = ["| System | Architecture | Runs the tests | Installs or starts a release |", "|---|---|---|---|"]
    return "\n".join([BEGIN, "", *head, *rows, "", END])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--check", action="store_true", help="exit 1 when a page is stale")
    parser.add_argument("--root", type=Path, default=ROOT)
    args = parser.parse_args()
    try:
        block = table(args.root)
    except KeyError as unknown:
        print(f"gen_ci_systems: add the runner {unknown} to RUNNERS", file=sys.stderr)
        return 1
    stale = 0
    for page in PAGES:
        path = args.root / page
        text = path.read_text(encoding="utf-8")
        new = re.sub(re.escape(BEGIN) + ".*?" + re.escape(END), lambda _: block, text, flags=re.S)
        if BEGIN not in text or new != text:
            stale = 1
            if not args.check:
                path.write_text(new, encoding="utf-8")
            else:
                print(f"{page}: the table of CI systems is stale; run python3 tools/docs/gen_ci_systems.py", file=sys.stderr)
    return stale if args.check else 0


if __name__ == "__main__":
    sys.exit(main())
