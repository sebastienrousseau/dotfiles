<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Security policy

Canonical location for this project's security policy. `.github/SECURITY.md`
is a pointer at this file.

## Supported versions

| Version | Supported          |
| ------- | ------------------ |
| 0.2.x (latest) | :white_check_mark: |
| main branch     | :white_check_mark: |
| older releases  | :x:                |

## Vulnerability severity levels

We classify vulnerabilities using the following severity levels:

| Severity | Description                                      |
| -------- | ------------------------------------------------ |
| Critical | Immediate threat, active exploitation possible   |
| High     | Significant risk, could lead to data exposure    |
| Medium   | Moderate risk, limited impact                    |
| Low      | Minimal risk, informational                      |

## Response SLA

We respond to security issues promptly:

| Severity | Initial response | Resolution target |
| -------- | ---------------- | ----------------- |
| Critical | 24 hours         | 48 hours          |
| High     | 72 hours         | 7 days            |
| Medium   | 5 business days  | 30 days           |
| Low      | 10 business days | 90 days           |

## Security contact

For security-related inquiries:

- **Primary**: GitHub Security Advisories (preferred)
- **Email**: <security@sebastienrousseau.com>

## Encrypted disclosure

For reports that contain PII, exploit chains, or details of internal
infrastructure, encrypt your message to the maintainer's GPG key
before sending.

**Key fingerprint** (verify before encrypting):

```text
55AF AD36 4FD9 DB38 19E6  1F0C 8D68 8FAF A914 4693
```

The same fingerprint without spaces (machine-friendly form):
`55AFAD364FD9DB3819E61F0C8D688FAFA9144693`

**Fetch the public key** via Web Key Directory (WKD):

```sh
gpg --auto-key-locate clear,wkd --locate-keys security@sebastienrousseau.com
```

Cross-verify the same fingerprint against the active-key table in
[`docs/security/KEY_ROTATION.md`](docs/security/KEY_ROTATION.md) and
the in-repo copy of the key,
[`docs/security/security-pubkey.asc`](docs/security/security-pubkey.asc).
The `verify-gpg-wkd.yml` workflow checks weekly, and on every change to
the key files, that the WKD-served key and the in-repo copy carry the
same fingerprint. A mismatch means the key in your hand is not the
disclosure key: stop and contact the maintainer through GitHub.

Full reporter workflow (encrypt → send → verify acknowledgement) is
in [`docs/security/DISCLOSURE.md`](docs/security/DISCLOSURE.md).
Key rotation policy and history are in
[`docs/security/KEY_ROTATION.md`](docs/security/KEY_ROTATION.md).

## Signing keys

Commits and tags are signed with SSH ed25519 keys, one per maintainer
machine, published in [`KEYS.asc`](KEYS.asc), which doubles as a
`git allowed_signers` file and carries a verification guide. The GPG
key described above is used **only** for encrypted vulnerability
reports and never signs releases.

Release artefacts carry stronger, CI-generated provenance — sigstore
keyless signatures, SLSA attestations, SHA256SUMS and a CycloneDX
SBOM. See [`pkg/VERIFY.md`](pkg/VERIFY.md) and
[`docs/security/VERIFY_RELEASE.md`](docs/security/VERIFY_RELEASE.md).

## Hardening posture and fuzzing

Architectural posture, the threat model, and the input-parsing fuzzing
story (Go harnesses ported from the shell surfaces, a committed
regression corpus replayed on every push, a short fuzzing window on PRs
that touch a parser, and the ClusterFuzzLite build checked on PRs,
OSS-Fuzz pending) are documented in
[`docs/security/THREAT_MODEL.md`](docs/security/THREAT_MODEL.md) and
[`docs/security/FUZZING.md`](docs/security/FUZZING.md).

## Supply chain

Provenance policy, pinning rules, and the allowlists that back them
live in [`supply-chain/`](supply-chain/README.md).

## Reporting a vulnerability

Please use GitHub Security Advisories for private disclosure:

- <https://github.com/sebastienrousseau/dotfiles/security/advisories>

We'll acknowledge reports and provide a fix timeline when possible.

## Responsible disclosure policy

We kindly ask security researchers to:

1. **Report privately** - Use GitHub Security Advisories or email; do not open public issues
2. **Provide details** - Include steps to reproduce, affected versions, and potential impact
3. **Allow time** - Give us reasonable time to address the issue before public disclosure
4. **Act in good faith** - Do not access or modify data that is not yours

We commit to:

1. **Acknowledge** your report within the SLA timeframe
2. **Investigate** and keep you informed of progress
3. **Credit** researchers who follow responsible disclosure (unless anonymity is requested)
4. **Not pursue** legal action against researchers acting in good faith

## AI-generated vulnerability reports

Automated or AI-assisted reports are triaged under a strict verification budget: every report must include a minimal, self-contained reproduction on a supported release. Unverified scanner output or speculative reports without a working reproducer may be closed without extended back-and-forth so maintainer time stays focused on real defects.

## Regulatory status (EU Cyber Resilience Act)

`dotfiles` is developed and distributed strictly as non-commercial free and open-source software (Decision D11) with no paid tier, hosted control plane, or telemetry, placing it outside EU Cyber Resilience Act (CRA) commercial manufacturer obligations. Releases still ship with CycloneDX/SPDX SBOMs, SLSA build provenance, and signed tags so commercial downstream users can meet their own compliance duties.

## OpenSSF Scorecard ceiling

This is a single-maintainer repository (Decision D24). Three OpenSSF Scorecard checks — `Code-Review` (0), `Contributors` (0), and `Branch-Protection` (3, awaiting a second reviewer) — are structurally capped under a single maintainer, giving an overall ceiling of approximately **8.6 / 10** when every code-controlled check is at 10.
