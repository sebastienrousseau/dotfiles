#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""Check that every standard the project names is claimed truthfully.

docs/security/claims.toml says what may be claimed and what proves it. This
fails when one of the public pages (PAGES)

  - names a standard that has no entry there;
  - says more than its entry allows (`overstates`), or calls the project
    certified, compliant, conformant or accredited without "not";

when README.md names one on a line without a link to the evidence, or when
an entry's evidence, or the CI job that guards it, no longer exists.

Usage: check-claims.py [--root DIR]
Exit codes: 0 all true; 1 one line per problem.
"""

from __future__ import annotations

import argparse
import re
import sys
import tomllib
from pathlib import Path

PAGES = (
    "README.md", "SECURITY.md", "llms.txt", "docs/index.md", "docs/ASSURANCE.md", "docs/GOVERNANCE.md",
    "docs/MAINTAINERS.md", "docs/security/README.md", "docs/security/COMPLIANCE.md",
)
REGISTER = "docs/security/claims.toml"

# Standards, laws and marks a project like this one is asked about.
STANDARDS = re.compile(
    r"\bSLSA\b|\bSPDX (?:SBOM|2\.)|CycloneDX|\bSBOMs?\b|[Ss]igstore|[Cc]osign\b|Scorecard\b|Best Practices\b|\bWCAG\b"
    r"|\bISO(?:/IEC)? ?\d{4,5}|\bSOC ?[123]\b|\bGDPR\b|\bHIPAA\b|\bPCI[ -]DSS\b|\bFIPS\b|\bNIST\b|\bFedRAMP\b"
    r"|\bOpenChain\b|\bCyber Resilience Act\b|\bCRA\b|\bAI Act\b|\bCommon Criteria\b"
)
BOAST = re.compile(r"\b(?:certified|compliant|conformant|accredited)\b", re.I)
DENIAL = re.compile(r"\b(?:not|never|no|nor)\b", re.I)
STATUSES = ("met", "aligned", "external", "none")


def paragraphs(text: str) -> list[tuple[int, str]]:
    """(line number, text) of each paragraph, table row, list item or heading."""
    out: list[tuple[int, str]] = []
    for number, line in enumerate(text.splitlines(), 1):
        fresh = not line.strip() or re.match(r"\s*(?:[-*|#>]|\d+\.)", line)
        if fresh or not out or not out[-1][1]:
            out.append((number, line.strip()))
        else:
            out[-1] = (out[-1][0], f"{out[-1][1]} {line.strip()}")
    return [(number, body) for number, body in out if body]


def overstated(body: str, claim: dict) -> bool:
    if claim["status"] == "none":
        return not DENIAL.search(body)
    allowed = claim.get("except")
    if allowed and re.search(allowed, body):
        return False
    return any(re.search(p, body) for p in claim.get("overstates", []))


def check_paragraph(where: str, body: str, claims: list[dict]) -> list[str]:
    named = {m.group(0) for m in STANDARDS.finditer(body)}
    problems = [
        f"{where}: names {name}, which {REGISTER} has no entry for"
        for name in sorted(named) if not any(re.search(c["names"], name) for c in claims)
    ]
    mine = [c for c in claims if re.search(c["names"], body)]
    problems += [f"{where}: says more than is true; what may be said: {c['says']}" for c in mine if overstated(body, c)]
    if named and BOAST.search(body) and not DENIAL.search(body):
        problems.append(f"{where}: claims to be {BOAST.search(body).group(0).lower()}; nobody has certified this project")
    if named and where.startswith("README.md:") and not re.search(r"\]\(|href=", body):
        problems.append(f"{where}: names {', '.join(sorted(named))} without a link to the evidence")
    return problems


def check_pages(root: Path, claims: list[dict]) -> list[str]:
    problems = []
    for page in PAGES:
        path = root / page
        if not path.is_file():
            problems.append(f"{page}: is missing")
            continue
        for number, body in paragraphs(path.read_text(encoding="utf-8")):
            problems += check_paragraph(f"{page}:{number}", body, claims)
    return problems


def check_evidence(root: Path, claim: dict) -> list[str]:
    what, status = claim["names"], claim["status"]
    problems = [] if status in STATUSES else [f"{REGISTER}: {what}: status is not one of {', '.join(STATUSES)}"]
    if not claim.get("evidence") and status != "none":
        problems.append(f"{REGISTER}: {what}: no evidence")
    needed = list(claim.get("evidence", []))
    if "job" in claim:
        job = claim["job"]
        needed.append({"file": f".github/workflows/{job['workflow']}", "has": f"name: {job['name']}"})
    elif status == "met":
        problems.append(f"{REGISTER}: {what}: met, but no job guards it")
    for item in needed:
        path = root / item["file"]
        if not path.is_file():
            problems.append(f"{REGISTER}: {what}: {item['file']} is gone")
        elif item["has"] not in path.read_text(encoding="utf-8"):
            problems.append(f"{REGISTER}: {what}: {item['file']} no longer has \"{item['has']}\"")
    return problems


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    root = parser.parse_args(argv).root
    claims = tomllib.loads((root / REGISTER).read_text(encoding="utf-8"))["claim"]
    problems = [p for claim in claims for p in check_evidence(root, claim)] + check_pages(root, claims)
    for problem in problems:
        print(f"check-claims: {problem}", file=sys.stderr)
    if not problems:
        print(f"check-claims: {len(claims)} claims, all with evidence")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
