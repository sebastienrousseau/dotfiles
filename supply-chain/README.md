<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# `supply-chain/` — dependency provenance policy and state

In a Rust project this directory holds `cargo-vet` audits and
`cargo-deny` state. This project is mostly bash, Go-template and Lua
(with small Go and Rust components): there is no `cargo-vet`
equivalent for shell, and inventing a tool that no
CI job runs would be worse than having none — an unenforced policy
file is a claim, not a control.

So this directory documents the provenance policy that **is** enforced,
names the job that enforces each rule, and holds the allowlists those
jobs read.

## The policy

Every external input to a build or CI run must be immutable and
verifiable at the point of use. Eight categories, each with its control:

| # | Category | Rule | Enforced by |
|---|---|---|---|
| 1 | Third-party GitHub Actions | Pinned to a 40-hex commit SHA, with the human-readable version in a trailing comment | OpenSSF Scorecard `Pinned-Dependencies`; reviewed on every PR that touches a workflow |
| 2 | Reusable workflows | Same-repository workflows use the local form (`uses: ./.github/workflows/<file>.yml`), so a PR runs the workflow code under test; external reusable workflows are pinned to a 40-hex commit SHA | [`tools/ci/lint-reusable-pins.sh`](../tools/ci/lint-reusable-pins.sh), run by `ci.yml` job *Lint / Reusable Workflow Pins* |
| 3 | Container base images | `FROM image:tag@sha256:<digest>` | Reviewed on PR; Checkov (`security-enhanced.yml`, `ci-enforced.yml`). Not yet universal: `fuzz/oss-fuzz/Dockerfile` uses an unpinned OSS-Fuzz base, and images that workflows start with `docker run` (hadolint, Grype, the distro test matrix) are pinned by tag only |
| 4 | Binaries fetched at build time | Downloaded then checked against a committed SHA256 | [`../security/remote-installers.sha256`](../security/remote-installers.sha256) via [`tools/ci/check-remote-installers.sh`](../tools/ci/check-remote-installers.sh) |
| 5 | Package dependencies (npm, PyPI, Actions) | Locked, and screened against advisory data on every PR | `dependency-review.yml`, `deps-dev-validation.yml` ([`tools/ci/check-deps-dev.sh`](../tools/ci/check-deps-dev.sh)), `sbom-diff.yml` (Grype) |
| 6 | Every version locked in `go.sum`, `Cargo.lock`, `package-lock.json`, `requirements*.txt` and `mise.lock` | No advisory on osv.dev, unless [`osv-exceptions.toml`](osv-exceptions.toml) accepts it until a date | [`tools/ci/check-osv-lockfiles.py`](../tools/ci/check-osv-lockfiles.py), before *Merge Gate* on every PR and weekly in `security-enhanced.yml` |
| 7 | Every package a manifest asks for | Its reason is in [`dependencies.tsv`](dependencies.tsv), and no lockfile holds more packages than [`dependency-baseline.tsv`](dependency-baseline.tsv) | [`tools/ci/check-dependency-baseline.py`](../tools/ci/check-dependency-baseline.py), on every PR |
| 8 | Rust crates | On the list of accepted crates in [`rust-policy.toml`](rust-policy.toml), from crates.io, with a checksum | [`tools/ci/check-rust-supply-chain.py`](../tools/ci/check-rust-supply-chain.py), in the same two places |

There is exactly one documented exception, and it is structural rather
than a lapse: the SLSA generic generator
(`slsa-framework/slsa-github-generator`) refuses to run when invoked
by commit SHA — it validates that its caller reference is a
`refs/tags/vX.Y.Z` — so it is pinned to the exact release tag
`v2.1.0`. OpenSSF Scorecard exempts it for the same reason. Rationale <!-- version-sync:keep -->
and the verification step before any tag bump:
[`../docs/security/CI_PINNING.md`](../docs/security/CI_PINNING.md).

## Lockfiles

| File | Covers | `--locked` in CI |
|---|---|---|
| `mise.lock` | The local development toolchain | No: no CI job runs `mise install` |
| `requirements-contracts.txt` | Contract tests (Python), hash-pinned, compiled from `requirements-contracts.in` | Yes: `core-contracts.yml` installs with `pip install --require-hashes` |
| `package.json` | The npm package; it has no dependencies | Nothing to lock |
| `flake.lock`, `nix/flake.lock` | Nix dev shell and package outputs | Yes |
| `go.sum` files (`fuzz/`, `core/`, the Go modules under `defaults/dot_local/share/`) | Go dependencies | Yes: `go test` / `go build` verify checksums |
| `lib/wasm-tools/Cargo.lock`, `lib/wasm-tools/fuzz/Cargo.lock`, `Cargo.lock` of `dot-ui` and `dot-ai-tui`, and of the fuzz targets of `dot-ai-tui` | Rust components and their fuzz targets | Yes: `rust.yml`, `rust-helpers.yml` and the release run `cargo --locked` |

When osv.dev cannot be reached the check fails with its own exit status (2)
and says that nothing was checked: run the job again.

### What the osv.dev check does not cover

- **`flake.lock` and `nix/flake.lock`.** They lock commits of nixpkgs and of
  flakes. OSV has no nixpkgs ecosystem and files no advisory against those
  repositories, so asking would always answer "nothing known". Every run
  prints that they are not covered. Dependabot does not move them either:
  the packages are as patched as the nixpkgs commit is recent.
- **Modules only named in `go.sum`.** A `/go.mod` line records a version that
  was looked at while choosing versions. Its code is never downloaded.
- **Tools installed at a floating version** (`latest` in mise's conf.d) are
  not in a lockfile of this repository.

### Accepting a new Rust crate

The check names the crate and the line to add. Look at who publishes it, how
old it is and whether it runs code while building (a `build.rs` or a
proc-macro), see what pulls it in with `cargo tree -i <crate>`, and add its
name to `crates` in `rust-policy.toml` in the same pull request. A crate that
nothing uses any more must leave the list. A new version of an accepted crate
needs no entry.

## Allowlists and exception registers

Time-bounded exceptions live in files, not in reviewers' heads:

| File | What it allows | Expiry policy |
|---|---|---|
| [`../docs/security/DEPS_DEV_EXCEPTIONS.md`](../docs/security/DEPS_DEV_EXCEPTIONS.md) | One `(ecosystem, package)` advisory suppression each | Every entry carries an expiry date |
| [`../docs/security/CI_EGRESS_ALLOWLIST.md`](../docs/security/CI_EGRESS_ALLOWLIST.md) | Network endpoints reachable under `harden-runner` block mode | Reviewed when a job moves to block mode |
| [`../docs/security/SHELL_EXEMPTIONS.md`](../docs/security/SHELL_EXEMPTIONS.md) | Files exempt from the `set -euo pipefail` preamble rule | Each needs a stated justification |
| [`../.gitleaksignore`](../.gitleaksignore), [`../.secrets.baseline`](../.secrets.baseline) | Known non-secrets | Regenerated when the tree changes |
| [`osv-exceptions.toml`](osv-exceptions.toml) | One advisory for one package | Every entry carries an expiry date and a reason |
| [`rust-policy.toml`](rust-policy.toml) | The Rust crates that may be in `Cargo.lock` | An entry nothing uses fails the check |
| [`../config/trivyignore`](../config/trivyignore) | Accepted container findings | Reviewed per release |

A blanket suppression is never acceptable. An exception names one
thing, says why, and expires.

## Outputs

What the pipeline produces so that *consumers* can do their own
verification, rather than trusting this document:

| Artefact | Format | Workflow |
|---|---|---|
| SBOM | CycloneDX 1.6 JSON | `release-package-dot.yml` |
| SBOM | SPDX 2.3 JSON | `security-release.yml` |
| Build provenance | SLSA / in-toto, `gh attestation verify` | `release-package-dot.yml` |
| Signatures | sigstore keyless (Fulcio + Rekor) | `release-package-dot.yml`, `security-release.yml` |
| Checksums | `dot-<version>.SHA256SUMS`, signed `ALL_SHA256SUMS` | `release-package-dot.yml`, `security-release.yml` |

Consumer-side recipes: [`../pkg/VERIFY.md`](../pkg/VERIFY.md).

## What this policy does not cover

Stated plainly, because the gaps matter more than the coverage:

- **No human audit of transitive dependency source.** There is no
  `cargo-vet`-style register of "someone read this code". The controls
  above establish *immutability and provenance*, not trustworthiness
  of the upstream author.
- **Reproducible by us, not yet by anyone else.** CI builds every release
  twice with the release's own scripts, on two machines and in two folders,
  and fails unless the archives, the installer, the `.deb`, the `.rpm` and the
  compiled helpers are byte for byte the same (`release-build.yml`,
  `tools/ci/compare-release-builds.sh`). Both builds use GitHub's runners and
  the same day's distribution packages; no independent party rebuilds a
  release. The SBOMs record when they were made and are not reproducible.
- **No runtime dependency pinning for the user's machine.** `dot`
  invokes chezmoi, git and optional tools from the user's `PATH`. The
  floors are documented in
  [`../docs/MINIMUM-TOOLCHAIN.md`](../docs/MINIMUM-TOOLCHAIN.md); their
  provenance is the user's package manager's problem, not this
  repository's.

Threat model behind these choices:
[`../docs/security/THREAT_MODEL.md`](../docs/security/THREAT_MODEL.md).
