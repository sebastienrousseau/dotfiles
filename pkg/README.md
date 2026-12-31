<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# `pkg/` — packaging inputs, one directory per format

Each directory holds the template the release pipeline rewrites for a
tag. None of them is edited by hand at release time; the workflows
listed below hash the published artefact and substitute the version
and digest.

| Directory | Format | Rendered by | Published to |
|---|---|---|---|
| [`brew/`](brew/dot.rb) | Homebrew formula | `release-distribute-homebrew.yml` | PR to `sebastienrousseau/homebrew-tap` |
| [`scoop/`](scoop/dot.json) | Scoop manifest | `release-distribute-scoop.yml` | PR to `sebastienrousseau/scoop-bucket` |
| [`aur/`](aur/PKGBUILD) | Arch PKGBUILD | `release-distribute-aur.yml` | push to `aur.archlinux.org` |
| [`deb/`](deb/build-deb.sh) | Debian package | `release-build.yml` | the GitHub release |
| [`rpm/`](rpm/dot.spec) | RPM package | `release-build.yml` | the GitHub release |
| [`alpine/`](alpine/APKBUILD) | Alpine APKBUILD | `tools/ci/render-route.sh` | by hand, to `aports` |
| [`nixpkgs/`](nixpkgs/package.nix) | Nixpkgs package | `tools/ci/render-route.sh` | by hand, to `nixpkgs` |
| [`nix/`](nix/README.md) | Nix flake (pointer) | — | `nix/flake.nix` in-repo |
| [`docker/`](docker/README.md) | Container (none published, and why) | — | — |

The Homebrew formula and the PKGBUILD install through the archive's own
`make install`, and the Scoop manifest shims `bin/dot.ps1` from the zip.
`tests/unit/release/test_pkg_recipes.sh` runs each recipe against a
staged archive and fails unless the installed CLI runs a bundled
plugin's command.

- **Verifying an artefact:** [`VERIFY.md`](VERIFY.md)
- **Packaging for a new distro:** [`../docs/packaging.md`](../docs/packaging.md)
- **Release pipeline:** [`../docs/operations/RELEASE_PIPELINE.md`](../docs/operations/RELEASE_PIPELINE.md)

`install-routes.yml` builds each package from the release archive, and
installs, runs and removes it on its own system, on every release pull
request.
