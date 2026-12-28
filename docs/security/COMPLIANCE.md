---
render_with_liquid: false
---

# Standards and Compliance

This project is **not certified** against any standard and nobody outside it
has audited it. Its controls are designed to align with the standards below,
and this page says which control answers which, and what shows it works.

Certification is for organisations, not for a set of configuration files. If
yours is certified, these controls are evidence you can use; they do not make
your workstation, or you, compliant with anything.

## What the project says about each standard

Every standard named in the README, `SECURITY.md` and the pages beside this
one has an entry in [`claims.toml`](claims.toml): what may be said, the
evidence, and the CI job that fails when it stops being true. The Merge Gate
runs `tools/ci/check-claims.py`, which refuses a claim without evidence.
`main` takes only commits with a green Merge Gate, and releases are tagged
from `main`, so a claim whose evidence is gone does not reach one.

| Standard | What is true | Evidence |
|----------|--------------|----------|
| SLSA v1 | Build provenance for every installable file (Level 2, made by GitHub's attestation service); Level 3 for the SBOM | [Verify a release](VERIFY_RELEASE.md) |
| SPDX 2.3, CycloneDX | One list of components in each format per release; a malformed one stops the release | [`check-sbom.py`](../../tools/release/check-sbom.py) |
| Sigstore | Release files are signed by the workflow that made them, with no stored key | [Verify a release](VERIFY_RELEASE.md) |
| OpenSSF Scorecard | A public score, with the ceiling one maintainer can reach | [Scorecard](SCORECARD.md) |
| OpenSSF Best Practices | The passing badge | [Project 12840](https://www.bestpractices.dev/projects/12840) |
| WCAG 2.2 | Theme colours keep AAA contrast; this site is built with automatic AA checks, and a finding fails the build. No person has audited it | [Site build](../site/README.md) |
| ISO/IEC 29147 and 30111 | How reports are received and handled follows their structure; not certified | [Security policy](../../SECURITY.md), [disclosure](DISCLOSURE.md), [incident response](INCIDENT_RESPONSE.md) |
| ISO/IEC 27001:2022, SOC 2 | Used as a guide, in the table below; not certified and not audited | This page |
| GDPR | The project collects no personal data | [Privacy](../../PRIVACY.md) |
| EU AI Act, EU Cyber Resilience Act | The maintainer's own reading of their scope; not legal advice | [AI Act](AI_ACT_COMPLIANCE.md), [security policy](../../SECURITY.md) |

No claim is made about OpenChain, HIPAA, PCI DSS, FIPS or ISO 13485. OpenChain
(ISO/IEC 5230 and 18974) is a declaration only the owner can make.

## Controls

The numbers are those of ISO/IEC 27001:2022, Annex A, and of the SOC 2 Trust
Services Criteria (not certified against either).

| Control | ISO 27001 | SOC 2 | How it is met | What shows it |
|---------|-----------|-------|---------------|---------------|
| Access to the source | A.8.4 | CC6.1 | Signed commits, required on `main`; no direct push | [Branch protection](../../.github/BRANCH_PROTECTION.md), [commit signing](COMMIT_SIGNING.md) |
| Unauthorised or malicious software | A.8.7 | CC6.8 | Install, update and plugins check signer and digest, and stop when either is wrong | [Update verification](UPDATE_VERIFICATION.md) |
| Known vulnerabilities | A.8.8 | CC7.1 | Lockfiles against osv.dev, govulncheck, CodeQL, dependency review | [CI gates](../../DEVELOPMENT.md) |
| Configuration and change | A.8.9, A.8.32 | CC8.1 | Every change is a pull request behind the Merge Gate; an apply can be rolled back | [CI gates](../../DEVELOPMENT.md) |
| Logging | A.8.15 | CC7.2 | One local log per domain, pruned after 30 days; nothing is sent | [Privacy](../../PRIVACY.md) |
| Cryptography and secrets | A.8.24 | CC6.1 | age or the system's keychain; three scanners keep secrets out of the history | [Secrets](SECRETS.md), [encryption](ENCRYPTION.md) |
| Secure development and testing | A.8.25, A.8.28, A.8.29 | CC8.1 | Tests, mutation tests, fuzzing and proofs on pull requests | [Assurance](../ASSURANCE.md), [fuzzing](FUZZING.md) |
| Supply chain | A.5.21 | CC9.2 | Actions pinned by commit, allow-listed sources, signed releases | [CI pinning](CI_PINNING.md) |
| Incidents | A.5.24, A.5.26 | CC7.3, CC7.4 | Private reports, response times, advisories | [Incident response](INCIDENT_RESPONSE.md) |

What one maintainer cannot offer: approval by a second person, separation of
duties, and an audit by somebody independent.

## Vulnerability response

The response times are in the [security policy](../../SECURITY.md#response-sla).

## Checking it yourself

```bash
python3 tools/ci/check-claims.py          # every claim has its evidence
dot fleet posture show                    # what is true of this machine
bash tools/release/verify-release.sh vX.Y.Z   # a published release
```
