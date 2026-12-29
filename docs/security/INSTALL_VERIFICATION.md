---
render_with_liquid: false
---

# Install Verification

What the installer checks before it changes your computer, why, and what to
do when a check fails.

## What is verified

Three things are checked, in this order, before a file in your home folder
changes:

### 1. The installer itself

The [install command](../../README.md#install) names one release, downloads
its installer and compares it with a hash written in the README
(`sha256sum -c`, or `shasum -a 256 -c` on a Mac). When the two differ, the
installer does not start.

### 2. The `chezmoi` program

`install.sh` prefers the bundled checksum-verified installer at
`tools/ci/install-chezmoi-verified.sh`. A release-pinned standalone copy uses
the same verification algorithm embedded in `install.sh`, so the secure path
does not depend on another unverified download. Both implementations:

- Resolves the platform (`uname -s` + `uname -m`).
- Looks up the archive's expected SHA-256 in a table **committed in
  this repository** (reviewed against the upstream checksums file when
  the chezmoi version is bumped). For a version not in the table, the
  caller must export `CHEZMOI_SHA256` after reviewing the release;
  otherwise the install stops.
- Downloads `chezmoi_<version>_<os>_<arch>.tar.gz` from the official
  `twpayne/chezmoi` GitHub release.
- Verifies the downloaded archive against the pinned SHA-256 using
  `shasum -a 256 -c` / `sha256sum -c`.
- If the release's `chezmoi_<version>_checksums.txt` can be downloaded,
  cross-checks that it agrees with the pin, and aborts if it does not.
  The checksums file is optional: it comes from the same place as the
  archive, so it is a cross-check, not the source of trust.

No path pipes `get.chezmoi.io` or another moving remote script into a shell.
If there is no pin for the asset, the requested archive is absent, the
release checksums file disagrees with the pin, or the digest differs,
installation fails closed.

### 3. The dotfiles themselves

`install.sh` clones the release into a temporary folder beside `~/.dotfiles`
and checks it before anything is applied:

- The release tag carries a good SSH signature from a maintainer key. The keys
  are written into `install.sh`, so a changed clone cannot bring its own. They
  are the ones in [`KEYS.asc`](../../KEYS.asc); a test compares the two.
- The tag calls itself by the version you asked for, so an old signed release
  cannot stand in for a new one.
- The files checked out are exactly those of that tag.

When one of these fails, the clone is deleted, the installer says why and
stops with "Nothing was installed". The check needs `git` 2.34 or newer and
`ssh-keygen`. A folder that is already there, such as your own checkout of
`main`, is used as it is and not checked.

## Where the hash in the README comes from

The release workflow publishes `install.sh` as
`dotfiles-install-<version>.sh`, with a `.sha256` file beside it, a keyless
Sigstore bundle, a build attestation, and a line in the signed manifest of
the release. `scripts/version-sync.sh` writes the same version and hash into
the README when a release is prepared, and CI fails when they differ. The
`.sha256` file on the release's page shows the same hash.

## What to do if the hash doesn't match

If you run the verified install and `shasum -a 256 -c` reports
`FAILED`:

1. **Don't run the installer.** The hash mismatch means either the
   release was retagged (rare) or someone is MITM-ing your download.
2. Check the [Releases page](https://github.com/sebastienrousseau/dotfiles/releases)
   for the matching tag. The per-release `install.sh` SHA is
   embedded in the README at the time of that release; you can also
   recover it from the git history of `README.md`.
3. Release tags are immutable. If the README hash is stale, do not retag;
   correct the release process and publish a new patch version.

## What is NOT verified (yet)

- **deps.dev attestation lookup** for npm/Python deps used during
  install — tracked under #877.
- **Reproducible-build guarantee** for the chezmoi binary itself —
  out of scope; rely on the upstream project's release engineering.

## Negative-test coverage

`tests/unit/install/test_install_chezmoi_verified.sh` exercises the
verification path with a deliberately tampered checksum to confirm
the installer aborts. The test ships with the repo and runs on every
PR.

## References

- `install.sh` — the entry point.
- `tools/ci/install-chezmoi-verified.sh` — the SHA256-pinned
  chezmoi installer.
- `tests/unit/install/test_install_chezmoi_verified.sh` — the
  negative test.
- Issue [#858](https://github.com/sebastienrousseau/dotfiles/issues/858).
