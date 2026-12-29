---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Assurance

What the repository can show about its own quality and security, each
claim next to the command or file that produced it, and the security
posture by surface. The threat analysis behind it is
[`security/THREAT_MODEL.md`](security/THREAT_MODEL.md); how to report a
vulnerability is in
[`SECURITY.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/SECURITY.md).

## The evidence

The rating is a set of programs, and each one prints the command
next to the number.

```sh
dot doctor score             # system health and security scorecard
dot security score show -j   # workstation security posture, JSON
dot doctor --score           # tools, paths, portability, AI analysis
make test                    # the reliability audit CI runs
```

What the repository can show today:

- **OpenSSF Scorecard 8.3 / 10** at the last recorded snapshot
  (2026-10-29), written into
  [`docs/security/SCORECARD.md`](security/SCORECARD.md) with
  the per-check breakdown by `scripts/qa/scorecard-snapshot.sh`, run
  by hand. `scorecard.yml` runs the analysis weekly, and the README
  badge is live.
- **OpenSSF Best Practices: passing (100%)**, project
  [12840](https://www.bestpractices.dev/projects/12840).
- **Unit, integration, and regression suites**, a golden-snapshot suite for `dot --help` / `version` /
  `doctor` / `perf` / `health`, and an `install.sh` fuzz harness —
  see [`tests/README.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/tests/README.md).
- **Bash line coverage floor 98%** (97% for behavioural tests
  alone) measured by pure `xtrace`, no kcov, ratcheted up slice by
  slice with the history recorded in
  [`coverage.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/coverage.yml).
- **Lean 4 proofs of the decisions that matter most**, with no `sorry`:
  routing, locks, rollbacks, downloads, the AI policy and sandbox, secret
  quoting and more. Each is about a model, tied to the real code by
  vectors a test replays. Every feature has a theorem, but few have one
  about a decision of their own; for the others it is about being
  reached, refused or set correctly. The figures, which
  `make proof-check` keeps right, are in
  [`proofs/README.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/proofs/README.md),
  which also says what is left out.
- **Every third-party action SHA-pinned**, and Harden Runner in
  every workflow except `branch-drift-guard.yml`.

The gaps, so nobody has to find them:

- Scorecard's `Code-Review` check scores **0**: one maintainer,
  merges gated by CI rather than by a second reviewer.
- OSS-Fuzz onboarding is prepared under
  [`fuzz/oss-fuzz/`](https://github.com/sebastienrousseau/dotfiles/blob/main/fuzz/oss-fuzz/project.yaml) but
  **not yet submitted**; ClusterFuzzLite runs in the meantime.
- Repology tracks one packaging (AUR `dot-cli-git`); Homebrew and
  Scoop go through this project's own tap and bucket.
- Nushell sits at Tier 3 with under 5% feature parity
  ([ADR-011](adr/ADR-011-nushell-tier3-keep.md)).

Each number above names the command or the file that produced it.
The Scorecard breakdown is
[`docs/security/SCORECARD.md`](security/SCORECARD.md), the
coverage history is in
[`coverage.yml`](https://github.com/sebastienrousseau/dotfiles/blob/main/.github/workflows/coverage.yml), and
[`docs/STRUCTURE.md`](STRUCTURE.md) maps every top-level path
to the component that owns it.

## The security argument

The claim is that installing, updating or using the dotfiles does not let
someone other than the user run code or read secrets on the machine. The
[threat model](security/THREAT_MODEL.md) draws the trust boundary: the
user's own account is trusted, and everything that arrives over the network
or is named by someone else is not. Each step of the argument rests on the
sections below it.

| Someone could | Why it fails | Shown by |
| --- | --- | --- |
| Tamper with a download | The installer, the vendors' install scripts and the tools mise installs are checked against pinned SHA-256 sums, and a mismatch stops the run | Installer controls, below; `tests/unit/security/` |
| Publish a false release | Tags are signed by keys embedded in the installer, and files carry Sigstore signatures and SLSA provenance | [`VERIFY_RELEASE.md`](security/VERIFY_RELEASE.md) |
| Merge harmful code | Commits are signed, required checks gate `main`, and actions are pinned to a commit | Supply chain, below |
| Hide a command in a name, archive or setting | Outside text is passed as data, archives with links or path traversal are refused, and parsers are fuzzed | [`FUZZING.md`](security/FUZZING.md); `tests/unit/security/test_untrusted_names.sh` |
| Read stored secrets | Secrets stay in the keychain or encrypted with age, and files that hold them are readable only by the user | Secrets, below |
| Misuse an AI agent | Commands pass a policy check first, and MCP servers must be on a list | Agents and MCP, below |

Secure design principles, and where each one is applied:

- **Fail closed:** a check that cannot run counts as a failure.
- **Least privilege:** CI tokens are read-only unless a job needs more, and
  the CLI runs as the user; a step that needs root asks for it with `sudo`.
- **Complete mediation:** remote install scripts go through one verifier, and
  CI rejects a script that pipes a download to a shell instead.
- **Open design:** the checks, keys and gaps are public; only the private
  keys are secret.
- **Economy of mechanism:** encryption is left to age, SSH, Sigstore and TLS.
  The project writes none of its own.
- **Separate duties:** building, signing and publishing a release are separate
  jobs. One person still approves all of them, which is the largest gap.

Common weaknesses are countered by tools on every pull request: shellcheck
for quoting and word splitting, CodeQL and Checkov for injection and unsafe
settings, secret scanners for credentials, and `set -euo pipefail` for ignored
errors. What the argument does not cover is listed under the gaps above and
under residual risks in the threat model.

## Installer and remote-execution controls

- **No unverified download runs.** Where `chezmoi` is missing,
  `install.sh` fetches the release tarball through
  `tools/ci/install-chezmoi-verified.sh`, or, when that helper is not
  beside it, an embedded verifier that checks the tarball against a
  pinned SHA-256 (and the upstream checksum file when it can fetch
  it). Either refuses on mismatch and never falls back to a remote
  script.
- **Every third-party installer the framework can execute is
  allowlisted by SHA-256** in
  [`security/remote-installers.sha256`](https://github.com/sebastienrousseau/dotfiles/blob/main/security/remote-installers.sha256)
  (Claude, Kimi, Goose, Antigravity, xAI, and the rest). CI rejects
  any `curl | sh` that bypasses the verifier.
- **Size and structure limits.** `lib/dot/verified-download.sh` caps
  scripts at 512 KiB and archives at 100 MiB by default, caps
  checksum manifests at 2 MiB, and fails closed on empty files;
  registry archives are rejected when they contain path traversal
  or link entries. Fonts, distro signing keys, and binary archives
  go through the same path.
- **`dot config init` is HTTPS-only**, refuses to overwrite an existing
  source directory without `--force`, and prints the source URL it
  is about to run scripts from.
- **Self-healing never fetches mutable URLs.** Tool recovery uses
  exact mise / aqua pins with checksums.

## Secrets

- `dot secret` selects a provider by policy — macOS Keychain,
  `pass`, or an age-encrypted local store — and loads buckets into
  the environment on demand (`eval "$(dot secret export ai)"`), so
  keys are never in plaintext files or shell history.
- age and SOPS encrypt chezmoi-managed secret files at rest;
  `dot secret init` bootstraps the key, `dot secret key new` encrypts an
  SSH key locally, `dot secret cert` manages short-lived certificates.
- `dot secret check` audits hygiene and leakage surface on the
  workstation; gitleaks, detect-secrets, and TruffleHog run on every
  push and in pre-commit; the history-filtering procedure is written
  down in
  [`docs/security/HISTORY_FILTERING.md`](security/HISTORY_FILTERING.md).

## Agents and MCP

- Every agent runs under a bounded profile (`ask` / `plan` /
  `apply` / `audit`) with checkpoints and a session audit log;
  `dot fleet policy set strict` turns the profile RBAC from advisory
  into enforced.
- MCP servers must appear in `mcp-policy.json` and pass
  `dot mcp check` (policy, supply chain, config) before use.
- `dot attest` records the workstation state with the policy hash so
  an audit can check what an agent was allowed to do when it ran.

## Supply chain

- **Every third-party GitHub Action is pinned to a commit SHA**, and
  the pins are linted (`Lint / Reusable Workflow Pins`). The one
  tag reference is the SLSA generator reusable workflow, which its
  maintainers require to be referenced by release tag
  ([`docs/security/CI_PINNING.md`](security/CI_PINNING.md)).
- **Harden Runner in every workflow** except
  `branch-drift-guard.yml`, with the jobs proven local-only in
  egress-block mode and an explicit endpoint list
  ([`docs/security/CI_EGRESS_ALLOWLIST.md`](security/CI_EGRESS_ALLOWLIST.md)).
- **Releases carry provenance:** SLSA build provenance (Level 2) on
  every installable file (`gh attestation verify`), Level 3 for the SBOM,
  which is signed with Cosign keyless (Fulcio + Rekor), and one signed `ALL_SHA256SUMS`
  manifest covering every asset; the verification recipe is
  [`docs/security/VERIFY_RELEASE.md`](security/VERIFY_RELEASE.md).
- **Signed everything:** SSH ed25519 commit signatures enforced on
  `main`, signed annotated tags verified by workflow, DCO and PR
  signature checks required, GPG key published over WKD and checked
  weekly (`verify-gpg-wkd.yml`).
- **npm via OIDC trusted publishing** with provenance attached, no
  long-lived token.
- **Scans on every push:** dependency review (`fail-on-severity:
  high`), CodeQL, Checkov, Grype against the SBOM, Dependabot with
  grouped updates; OpenSSF Scorecard weekly, with the snapshot in
  [`docs/security/SCORECARD.md`](security/SCORECARD.md)
  refreshed by hand (`scripts/qa/scorecard-snapshot.sh`).
- **SPDX headers** on source files, checked by the copyright lint
  job.

## Template and cache surfaces

- Template injection is a real surface for a chezmoi tree: `.tmpl`
  files render with chezmoi data before deployment, so
  `.chezmoidata.toml` is schema-validated and the trust boundary is
  documented per surface in the threat model.
- `_cached_eval` output files under `~/.cache/shell/` are sourced on
  startup; the cache key includes the tool binary's mtime and
  realpath so a swapped binary invalidates its cache.
