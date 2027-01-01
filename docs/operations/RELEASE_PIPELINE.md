---
title: "Release Pipeline"
date: 2026-05-24
---

# Release Pipeline

End-to-end flow from a signed release tag to a fully signed,
distributed release on GitHub, npm, Homebrew, Scoop and the AUR.

Pushing a tag does not create a GitHub Release. The maintainer cuts a
release in four steps:

```sh
# 0. Release the programs first: a signed tag vX.Y.Z in dot-ai, dot-ui, dot-mcp
#    and dot-policy makes a draft in each. Read the four and make them public.
#    Then name their files here, and commit that before the tag of dotfiles.
python3 tools/release/pin-programs.py --version X.Y.Z
python3 tools/release/pin-parts.py --version X.Y.Z

# 1. Signed annotated tag, pushed (scripts/ops/release.sh does both)
git tag -s vX.Y.Z -m "dotfiles vX.Y.Z"
git push origin vX.Y.Z

# 2. A draft release, filled with every file and its signed manifest
tools/release/publish-release.sh vX.Y.Z NOTES.md

# 3. Read the draft on GitHub, then make it public
tools/release/publish-release.sh --publish vX.Y.Z

# 4. Release dot-top and dotfiles.github.io at the same version (ADR-021),
#    then check that every member and the install command on dotfiles.io are
#    there.
python3 tools/release/check-family.py --version X.Y.Z
```

Step 4 is easy to miss: no workflow here can release another repository,
and from v0.2.568 to v0.2.575 nobody did, so dotfiles.io went on
installing v0.2.567. `check-family.py` reads public pages and changes
nothing. It exits 1 and names each member that is not at the version, or
2 when one could not be read. The `family` job of
`release-attestation-check.yml` runs it every Monday without
`--version`; there a member may be a release behind for a day.

The tag push runs `verify-tag-signature.yml`, which fails if the tag is
lightweight or unsigned.

Every file goes on while the release is a draft, because a published release
takes none when immutable releases are on. GitHub starts no workflow for a
draft, so step 2 starts them itself, on the tag, and waits. A failure leaves
the draft as it is, seen only by maintainers: fix the cause and run step 2
again. Step 3 refuses a draft that holds a file its signed manifest does not
list. Do not create a release any other way: nothing would fill it.

```
   git tag -s + git push origin <tag>                       (you)
                  │
                  ├── on: push tags v*  → verify-tag-signature.yml
                  ▼
   publish-release.sh <tag> <notes>        draft release    (you)
                  │
                  ├── release-package-dot.yml → archives, installer,
                  │                             helpers, SBOM, bundles
                  ├── manual-publish.yml      → manual bundle + its checksums
                  ▼   both finished
                  ├── security-release.yml    → SPDX SBOM + SLSA provenance
                  │                           → ALL_SHA256SUMS over every
                  │                             file, signed, then verified
                  ▼
   publish-release.sh --publish <tag>      public release   (you)
                  │
                  └── on: release.published
                          ├── release-distribute-*.yml  → Homebrew, Scoop, AUR
                          ├── npm-publish.yml           → npm, GitHub Packages
                          ├── release-install-smoke.yml → clean install
                          ├── release-notes-audit.yml   → title and checksums
                          └── release-attestation-check.yml → every signature

   release-attestation-check.yml: also Mondays and on demand; opens an
   issue when a release does not verify; fails when the family's
   versions are apart
```

## Workflows

| Workflow | Trigger | Owns | Outputs |
|---|---|---|---|
| `verify-tag-signature.yml` | push of a `v*` tag | Fail unless the tag is annotated and carries a PGP or SSH signature. | Pass or fail on the tag push. |
| `release-build.yml` | called by `release-package-dot.yml` and, on release pull requests, `install-routes.yml` | `tools/release/build-release.sh`: deterministic `dot-VERSION.{tar.gz,zip}` (the CLI tree, man pages, completions, licences), the `.deb`, the `.rpm`, and `install.sh` as the standalone installer. `tools/release/build-go-helpers.sh`: the compiled helpers on amd64 and arm64: all four for Linux and, on a macOS runner, for macOS; `dot-mcp` and `dot-policy` for Windows. Both again on another runner in another folder, compared byte for byte. Each helper started on its own system. | Workflow artifacts, unsigned. |
| `release-package-dot.yml` | dispatch (`dry_run` defaults to true) | Sign and publish what `release-build.yml` builds. Sign the archives, the packages and the installer with Cosign keyless bundles; attest build provenance with `actions/attest-build-provenance`. The compiled helpers are signed and attested the same way. | Thirteen release assets: `dot-VERSION.tar.gz`, `.zip`, `.tar.gz.sigstore.json`, `.zip.sigstore.json`, `.cyclonedx.json`, `.SHA256SUMS`, `dotfiles-install-VERSION.sh`, `.sh.sha256`, `.sh.sigstore.json`, `dotfiles-cli_VERSION_all.deb`, `dotfiles-cli-VERSION-1.noarch.rpm` and a `.sigstore.json` for each. Thirteen more for the helpers: `dot-helpers-VERSION-{linux,darwin,windows}-{amd64,arm64}.tar.gz`, a `.sigstore.json` for each, and `dot-helpers-VERSION.SHA256SUMS`. Plus a GitHub build-provenance attestation over the archives, packages, installer and helpers. |
| `manual-publish.yml` (attach-release job) | dispatch with `release_tag` (the build also runs on manual changes pushed to `main` and on PRs) | Build the manual in every format and attach it. | `dotfiles.{pdf,epub,html,html.gz,txt,txt.gz}`, `html.tar.gz`, `dotfiles-md.tar.gz`, `search-index.json`, `dotfiles-manual.SHA256SUMS`. |
| `npm-publish.yml` | `release.published`, dispatch | Publish `@sebastienrousseau/dotfiles` to npmjs.com through OIDC Trusted Publishing with `--provenance`, and to GitHub Packages if that version is not there yet. | npm and GitHub Packages versions. |
| `security-release.yml` (sbom job) | dispatch (`dry_run` defaults to true) | Generate SPDX SBOM via anchore/sbom-action. Cosign keyless sign the SBOM. | `dotfiles-sbom.spdx.json` + `.sig` + `.pem`. |
| `security-release.yml` (provenance job) | needs sbom | SLSA L3 provenance via slsa-framework/slsa-github-generator. | `dotfiles-sbom.spdx.json.intoto.jsonl`. |
| `security-release.yml` (manifest job) | needs sbom + provenance, then waits for the complete asset set | Attach the provenance. Build `ALL_SHA256SUMS` over every release asset and Cosign-sign it. | `ALL_SHA256SUMS` + `.sig` + `.pem`, and `SHA256SUMS`, the same list. |
| `security-release.yml` (verify-release-integrity job) | needs sbom + provenance + manifest | Check the SBOM hash, the provenance asset, the SBOM signature, the manifest signature and every digest the manifest records. | Pass or fail. |
| `release-distribute-homebrew.yml` | `release.published`, dispatch | Hash `dot-VERSION.tar.gz`, regenerate `pkg/brew/dot.rb`, push branch + PR to `sebastienrousseau/homebrew-tap`. | One PR on the tap repo. |
| `release-distribute-scoop.yml` | `release.published`, dispatch | Hash `dot-VERSION.zip`, rewrite `pkg/scoop/dot.json` via jq (both 64bit + arm64 point at same zip), PR to `sebastienrousseau/scoop-bucket`. | One PR on the bucket repo. |
| `release-distribute-aur.yml` | `release.published`, dispatch | Hash `dot-VERSION.tar.gz`, set `pkgver` + `sha256sums` with `tools/ci/render-route.sh aur`, regenerate `.SRCINFO` via dockerised `makepkg`, push to `ssh://aur@aur.archlinux.org/dot-cli-git.git`. | One commit on AUR. |
| `release-install-smoke.yml` | `release.published`, dispatch | On `ubuntu-latest` and `macos-15`: download `dot-VERSION.tar.gz`, `gh attestation verify` it, then `make smoke`, `make install` into an empty prefix, run `dot version`, and `make uninstall`. | Pass or fail. |
| `release-attestation-check.yml` | `release.published`, weekly cron (Monday 07:00 UTC), dispatch | `tools/release/verify-release.sh` on the latest (or given) release, from v0.2.576: it is immutable; every expected file is there and matches the signed manifest, which lists every file; each archive, package, helper and the installer has a Sigstore bundle and provenance from `release-package-dot.yml` on that tag; the SBOM and the manifest are signed by `security-release.yml` on that tag. The `family` job compares the releases of dot-top and dotfiles.github.io, and the version dotfiles.io installs, with dotfiles' own. | Opens or comments on a tracking issue naming what does not verify; fails when the family is apart. |

## Order and readiness

`publish-release.sh` starts the signing workflow only after the packages and
the manual are on the draft, so `ALL_SHA256SUMS` covers every file. The
manifest job still checks that all 16 required assets are present before it
signs: five package and installer assets (`dot-VERSION.tar.gz`,
`dot-VERSION.zip`, `dotfiles-install-VERSION.sh` and its `.sha256` and
`.sigstore.json`), six manual formats plus their `dotfiles-manual.SHA256SUMS`, and the four
SBOM, signature and provenance assets. A failed manual build therefore blocks
the signed manifest. The integrity job then verifies the manifest's Cosign
identity and every recorded digest, on the draft.

`release.published` fires once, when the draft becomes public. Distribution,
the npm publish, the install smoke test and the notes audit start from it.

The three workflows can run again on a draft: `--clobber` replaces the files,
and the manifest is signed again over the new set. A published release is
final; a mistake in one is corrected by the next version.

## Secrets used

| Secret | Used by | Setup |
|---|---|---|
| `GITHUB_TOKEN` | every workflow (auto) | n/a |
| `TAP_PUSH_TOKEN` | `release-distribute-homebrew.yml`, `release-distribute-scoop.yml` (clone, commit the bump through the API so GitHub signs it, and open the PR on the tap and bucket repos; falls back to `GITHUB_TOKEN` when unset) | See `docs/security/AUTOMATION_SECRETS.md`. |
| `AUR_SSH_KEY` | `release-distribute-aur.yml` only | SSH ED25519 keypair; public key on the `srousseau` AUR profile, private key in this secret. |

`npm-publish.yml` needs no npm token: npmjs.com trusts the workflow
through OIDC Trusted Publishing.

## Distribution targets

| Target | Repo | First-run prereq |
|---|---|---|
| Homebrew | `sebastienrousseau/homebrew-tap` | Tap repo exists. Workflow creates the `Formula/dot.rb` path on first publish. |
| Scoop | `sebastienrousseau/scoop-bucket` | Bucket repo exists. Workflow creates `bucket/dot.json` on first publish. |
| AUR | `ssh://aur@aur.archlinux.org/dot-cli-git.git` | **Manual one-time step**: the maintainer must create the package entry via the AUR web UI before the workflow's `git clone` can succeed. The workflow retries the clone ten times, 30 s apart, then exits with an error pointing at the AUR package list. |

## Verifying a release

See `docs/security/VERIFY_RELEASE.md` for the consumer-facing
verification recipe. A release carries these attestations, and a
verifier can check any of them independently:

- Cosign keyless sigstore bundles for the archives, the `.deb`, the
  `.rpm`, the helpers and `dotfiles-install-VERSION.sh`.
- GitHub build-provenance attestations for the same files
  (`gh attestation verify`).
- The SPDX SBOM, its Cosign signature, and its SLSA provenance
  (`.intoto.jsonl`).
- The unified Cosign-signed manifest `ALL_SHA256SUMS` over every
  other asset.
- npm provenance on the published npm package.

## Known caveats

- **AUR `pkgname=dot-cli-git`**: AUR's `-git` convention means
  "tracks git HEAD", but the workflow publishes tagged stable
  releases. Either rename to plain `dotfiles` in
  `pkg/aur/PKGBUILD` and register that package, or accept the
  misnomer. Documented in the v0.2.503 PR (#895). Since 0.2.539 the
  PKGBUILD builds the release archive rather than the git head.
- **Signed-Releases retroactive**: the unified manifest landed in
  v0.2.503. Releases v0.2.500-502 carry the SBOM bundle only.
  We do not re-tag older releases (would break consumer pins). The
  OSSF Scorecard score climbs naturally as new releases land.
- **Rehearsal**: the release pull request is one. On a `feat/v*` branch
  Merge Gate waits for `install-routes.yml`, which builds every file with the
  release's scripts and installs them by every route. Its upgrade job
  (`tools/ci/drill-upgrade.sh`) installs the last public release on Ubuntu and
  macOS, with mise and with the installer script, updates it to the new archive
  with its own update command, and checks what the owner of that home then has:
  the version in new and open shells, the scheduled jobs, `dot doctor`, a second
  apply and a rollback. Only GitHub's list of releases is stood in for, and that
  update runs with `DOTFILES_INSECURE=1`, because the archive is not signed yet.
  The rehearsal has no right to sign, so to try the signing too, run `release-package-dot.yml` by hand with
  `dry_run` left at its default (`true`), on the branch to try, with the next
  release tag as `release_tag`: the tag need not exist. It builds, checksums,
  signs and verifies the artefacts, skips attestation and upload, and
  keeps the results as a workflow artifact. A `-rc` tag is not a
  rehearsal path: `release-install-smoke.yml` accepts only `vX.Y.Z`
  tags.

## See also

- `docs/security/VERIFY_RELEASE.md` — consumer-facing verification.
- `docs/security/CI_PINNING.md` — reusable workflow pin policy + the
  same-commit local reusable-workflow references.
- `docs/security/AUTOMATION_SECRETS.md` — how each automation secret
  is generated, scoped, and rotated.
