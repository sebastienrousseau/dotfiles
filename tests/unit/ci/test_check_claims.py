#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0 OR MIT
# Copyright (c) 2015-2026 Sebastien Rousseau
"""tools/ci/check-claims.py, run on a small project of its own."""

from __future__ import annotations

import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
PAGES = (
    "README.md", "SECURITY.md", "llms.txt", "docs/index.md", "docs/ASSURANCE.md", "docs/GOVERNANCE.md",
    "docs/MAINTAINERS.md", "docs/security/README.md", "docs/security/COMPLIANCE.md",
)
REGISTER = """
[[claim]]
names = "SLSA|SBOM"
status = "met"
says = "Level 2 for files, Level 3 for the SBOM."
overstates = ["SLSA L3"]
except = "Level 3 for the SBOM"
evidence = [{ file = "verify.sh", has = "attestation verify" }]
job = { workflow = "check.yml", name = "Verify" }

[[claim]]
names = "SOC 2"
status = "aligned"
says = "A guide."
evidence = [{ file = "verify.sh", has = "attestation" }]

[[claim]]
names = "HIPAA"
status = "none"
says = "Nothing."
"""


class Claims(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        for page in PAGES:
            self.write(page, "Nothing to claim.\n")
        self.write("docs/security/claims.toml", REGISTER)
        self.write("verify.sh", "gh attestation verify\n")
        self.write(".github/workflows/check.yml", "jobs:\n  a:\n    name: Verify\n")

    def write(self, name: str, text: str) -> None:
        path = Path(self.dir.name) / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def check(self) -> tuple[int, str]:
        run = subprocess.run([sys.executable, ROOT / "tools/ci/check-claims.py", "--root", self.dir.name],
                             capture_output=True, text=True, check=False)
        return run.returncode, run.stdout + run.stderr

    def refused(self, words: str) -> None:
        code, out = self.check()
        self.assertEqual(1, code, out)
        self.assertIn(words, out)
        self.assertEqual(1, out.count("check-claims:"), out)

    def test_true_claims_pass(self) -> None:
        self.write("README.md", "SLSA provenance ([evidence](docs/x.md)).\n")
        self.write("docs/ASSURANCE.md", "SLSA L3? Only Level 3 for the SBOM.\n\nSOC 2 is a guide:\nnot certified.\n\nNo claim about HIPAA.\n")
        self.assertEqual((0, "check-claims: 3 claims, all with evidence\n"), self.check())

    def test_an_overstated_level(self) -> None:
        self.write("docs/GOVERNANCE.md", "- Signed releases, SLSA L3\n  provenance.\n")
        self.refused("docs/GOVERNANCE.md:1: says more than is true; what may be said: Level 2 for files")

    def test_a_standard_without_an_entry(self) -> None:
        self.write("SECURITY.md", "\nWe follow FIPS 140.\n")
        self.refused("SECURITY.md:2: names FIPS, which")

    def test_a_claim_of_compliance_is_refused(self) -> None:
        self.write("docs/index.md", "SOC 2 compliant.\n")
        self.refused("docs/index.md:1: claims to be compliant")

    def test_no_claim_means_none(self) -> None:
        self.write("docs/index.md", "HIPAA ready.\n")
        self.refused("docs/index.md:1: says more than is true")

    def test_the_readme_links_its_evidence(self) -> None:
        self.write("README.md", "SLSA provenance.\n")
        self.refused("README.md:1: names SLSA without a link")

    def test_a_page_that_is_missing(self) -> None:
        (Path(self.dir.name) / "llms.txt").unlink()
        self.refused("llms.txt: is missing")

    def test_evidence_that_is_gone(self) -> None:
        self.write(".github/workflows/check.yml", "jobs:\n  a:\n    name: Other\n")
        self.refused('.github/workflows/check.yml no longer has "name: Verify"')
        self.write(".github/workflows/check.yml", "name: Verify\n")
        (Path(self.dir.name) / "verify.sh").unlink()
        self.assertIn("verify.sh is gone", self.check()[1])

    def test_a_claim_needs_evidence_and_a_job(self) -> None:
        self.write("docs/security/claims.toml", '[[claim]]\nnames = "SLSA"\nstatus = "met"\nsays = "x"\n')
        out = self.check()[1]
        self.assertIn("SLSA: no evidence", out)
        self.assertIn("SLSA: met, but no job guards it", out)
        self.write("docs/security/claims.toml", '[[claim]]\nnames = "SLSA"\nstatus = "sure"\nsays = "x"\nevidence = [{file="verify.sh", has="gh"}]\n')
        self.refused("status is not one of met, aligned, external, none")


if __name__ == "__main__":
    unittest.main(verbosity=1)
