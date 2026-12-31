---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Packaging guide

**Audience: distribution maintainers.** If you are packaging `dot` for
Debian, Fedora, Arch, Homebrew, nixpkgs, Scoop, or anything else, this
page is written for you. Everything a packager normally has to
reverse-engineer — the licence grant, the toolchain floor, how the
dependencies are pinned, how to build and test offline, and how to
verify what you downloaded — is here.

Existing packaging inputs live in [`pkg/`](https://github.com/sebastienrousseau/dotfiles/tree/main/pkg),
one directory per format.

## What this software is

A shell framework, not a compiled program. The shipped artefact is:

- `bin/dot` — the CLI dispatcher (bash)
- `lib/dot/`, `scripts/` — sourced bash libraries and subcommands
- `share/man/man1/dot.1` and one `dot-<domain>.1dot` per domain — the man
  pages, **generated** from the CLI's command registry at build time
  (not committed)
- `share/{bash-completion,zsh,fish}/…` and `share/completions/<shell>/` —
  the completions for five shells, also generated (not committed)
- `defaults/` — the chezmoi source tree the CLI applies to `$HOME`

There is nothing to compile and no architecture-specific output. The
release archive is `noarch`/`any`.

## Licence grant

**`Apache-2.0 OR MIT`** — the SPDX expression declared in
`package.json` and in `REUSE.toml`. Both full texts ship in the
repository and in the release archive as `LICENSE-APACHE` and
`LICENSE-MIT`, and `make install` places both under
`$(PREFIX)/share/doc/dotfiles/`.

This is a dual grant, not a conjunction: a downstream recipient may
comply with **either** licence, at their option. For distributions
that require a single choice, MIT is the permissive default; choose
Apache-2.0 if you want the explicit patent grant.

Per-file licensing is machine-readable via [REUSE](https://reuse.software/):
`REUSE.toml` at the repository root annotates the tree, and
`reuse lint` runs in CI. Vendored third-party material, where present,
is annotated separately and keeps its own licence.

## Minimum toolchain

Full policy, per-distro mapping, and the rules for when a floor may
rise: [`MINIMUM-TOOLCHAIN.md`](MINIMUM-TOOLCHAIN.md). The short form
for a packaging recipe:

| Dependency | Minimum | Kind |
|---|---|---|
| `bash` | 3.2 | **required at runtime** |
| `git` | 2.34 | required at runtime |
| `curl` | any | required by the bootstrap path only |
| `python3` | 3.11 | used by some commands and helper scripts; `dot --version` and `dot doctor` run without it |
| `chezmoi` | 2.75.0 | **required at runtime** — the CLI is a control plane over chezmoi |
| `zsh` / `fish` / `nushell` | 5.8 / 4.0 / 0.98 | optional; only if the user wants that shell's integration |
| `jq`, `gum`, `starship`, `fzf` | any | optional; enable JSON output, rich prompts, and interactive pickers |
| `go` | 1.26 | **build/test only**: fuzz harnesses, the Go TUIs and `dot-mcp`. Not needed to build or run the package. |

Suggested dependency split for a distro package: `Depends: bash (>= 3.2),
git (>= 2.34)`, and `chezmoi (>= 2.75.0)` where the distribution has it;
`Recommends: curl, jq, python3, zsh`; `Suggests: fish, nushell, gum,
starship, fzf`.

## Dependency pin model

Every dependency this project *builds and tests against* is pinned,
and every pin is committed:

| Surface | Pinned by | Notes |
|---|---|---|
| Development toolchain (node, go, rust, and ~20 CLI tools) | `mise.toml` + `mise.lock` | mise is the package manager; the lock carries checksums |
| Contract checks (Python) | `requirements-contracts.txt` | Hash-pinned (`--require-hashes`-compatible), compiled from `requirements-contracts.in`. The docs build (`tools/docs/build-site.sh`) uses the standard library only. |
| Node tooling | `package.json` | Dev-only |
| Go modules (`dot-mcp`, `dot-policy`, fuzz harnesses) | `go.mod` + `go.sum` | Verified via `go mod verify` and `govulncheck` in CI; not needed to run `dot` |
| Rust crates (`dot-ui`, `dot-ai-tui`, fuzz harnesses) | `Cargo.toml` + `Cargo.lock` | Locked with `--locked`; not needed to run `dot` |
| Nix | `flake.lock`, `nix/flake.lock` | Root flake provides the dev shell and `packages.dot` (the CLI); `nix/flake.nix` provides `packages.default` (the tools) |
| GitHub Actions | Same-commit paths for local reusable workflows; 40-hex SHA for external `uses:` | Enforced by `tools/ci/lint-reusable-pins.sh` and OpenSSF Scorecard |
| Container bases | `FROM image:tag@sha256:<digest>` | Policy in [`security/CI_PINNING.md`](security/CI_PINNING.md) |
| Binaries fetched during CI | `sha256sum -c` against a committed manifest | `security/remote-installers.sha256` |

None of these are needed to *build the package*: the release archive
is self-contained and its build has no network step. They exist so
that the tests you may want to run are reproducible.

Full provenance policy: [`supply-chain/README.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/supply-chain/README.md).

## The commands on this page

On each release pull request CI runs the command blocks below as they are
written (`tools/ci/drill-packager.sh`, from `install-routes.yml`); a comment
above the two it does not run says what does. The blocks for one system run
in order, in one shell, from a checkout of the tag with the release's
`dot-<version>.tar.gz` beside this repository's `README.md`. They share these
variables:

<!-- drill: all -->
```sh
tag=v0.2.582
version="${tag#v}"
pkgdir="$(mktemp -d)"
```

## Building the package

From a release tarball (recommended, as it is the attested artefact):

<!-- drill: archive -->
```sh
tar -xzf "dot-$version.tar.gz"
cd "dot-$version"
make install PREFIX=/usr DESTDIR="$pkgdir"
```

From a git checkout:

<!-- drill: checkout -->
```sh
make                                   # generates man page + completions into build/
make install PREFIX=/usr DESTDIR="$pkgdir"
```

Both honour `PREFIX` (default `/usr/local`) and `DESTDIR`, and install
to FHS paths:

```
$(DESTDIR)$(PREFIX)/bin/dot                                  -> symlink into libexec
$(DESTDIR)$(PREFIX)/lib/dotfiles/                            program tree
$(DESTDIR)$(PREFIX)/share/man/man1/dot.1, dot-<domain>.1dot
$(DESTDIR)$(PREFIX)/share/bash-completion/completions/dot
$(DESTDIR)$(PREFIX)/share/zsh/site-functions/_dot
$(DESTDIR)$(PREFIX)/share/fish/vendor_completions.d/dot.fish
$(DESTDIR)$(PREFIX)/share/doc/dotfiles/{LICENSE-APACHE,LICENSE-MIT,README.md,CHANGELOG.md}
```

Every directory is individually overridable — `BINDIR`, `MANDIR`,
`DOCDIR`, `LIBEXECDIR`, `BASHCOMPDIR`, `ZSHCOMPDIR`, `FISHCOMPDIR` —
for distributions whose layout differs. If your `BINDIR` and
`LIBEXECDIR` are not siblings under `PREFIX`, also set `DOT_LINK` to
the correct relative or absolute symlink target; `make install` fails
loudly rather than leaving a dangling link.

`make uninstall` removes exactly what `make install` placed.

## Graphviz has a dot too

Graphviz installs `/usr/bin/dot`, `dot.1` and, on Debian, a completion of that
name. Two packages that own one file cannot be installed together, and Debian
takes no two programs with one name. So a package for a distribution sets:

<!-- drill: skip, test_pkg_recipes.sh installs this beside files of graphviz -->
```sh
make install COMMAND=dot-cli PREFIX=/usr DESTDIR="$pkgdir"
```

The command, its man page and its completions are then `dot-cli`. Give
`installcheck` and `uninstall` the same variable. `dot-cli config apply` adds
`dot` to the user's own `~/.local/bin`, which is first on their `PATH`. The
recipes below for a distribution do this. The `.deb`, the `.rpm` and the AUR
package of our own releases install `dot`, and so not beside Graphviz.

## Testing offline

There are no vendored build dependencies to unbundle, and the checks a
packager cares about need no network. In the extracted release tarball:

<!-- drill: archive -->
```sh
make smoke                                        # run the CLI in place
make installcheck PREFIX=/usr DESTDIR="$pkgdir"   # the installed tree is complete and runs
make uninstall PREFIX=/usr DESTDIR="$pkgdir"      # and goes away again
```

In a git checkout:

<!-- drill: checkout -->
```sh
make installcheck PREFIX=/usr DESTDIR="$pkgdir"
```

Give `installcheck` the same variables as `install`. It verifies that the
`bin` symlink resolves, the man page and all three completions are present,
the licences are installed, and the installed binary reports the expected
version and renders help, from a sandboxed `HOME`, with no source checkout
and no network.

From a checkout you can also run the tests:

<!-- drill: skip, reliability-gate.yml runs both on every pull request -->
```sh
make test-unit      # unit tests
make examples       # every example under examples/ executed
```

`make test-integration` and anything under `install/provision/` **do**
touch the network and modify `$HOME`; do not run them in a build
chroot.

## Verifying what you downloaded

Do not package an unverified tarball. Every release carries four
independent attestations, and the consumer-side recipe with copy-paste
commands is in
[`pkg/VERIFY.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/pkg/VERIFY.md)
and [`security/VERIFY_RELEASE.md`](security/VERIFY_RELEASE.md).

Minimum a packager should do, with the `gh` CLI signed in and
[cosign](https://github.com/sigstore/cosign):

<!-- drill: release -->
```sh
repo=sebastienrousseau/dotfiles
workflows="https://github.com/$repo/.github/workflows"
gh release download "v$version" --repo "$repo" --clobber \
  --pattern "dot-$version.tar.gz" --pattern "ALL_SHA256SUMS*"

# SLSA build provenance on the tarball itself
gh attestation verify "dot-$version.tar.gz" --repo "$repo" \
  --cert-identity "$workflows/release-package-dot.yml@refs/tags/v$version"

# Or, without GitHub's attestations: the signed manifest covering every asset
cosign verify-blob \
  --certificate ALL_SHA256SUMS.pem --signature ALL_SHA256SUMS.sig \
  --certificate-identity "$workflows/security-release.yml@refs/tags/v$version" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ALL_SHA256SUMS
sha256sum --ignore-missing -c ALL_SHA256SUMS
```

`bash tools/release/verify-release.sh v<version>` checks every file of a
release this way, from v0.2.576. <!-- version-sync:keep -->

Tags are signed with an SSH ed25519 key published in
[`KEYS.asc`](../KEYS.asc),
which is itself a `git allowed_signers` file:

<!-- drill: release -->
```sh
git -c gpg.ssh.allowedSignersFile=KEYS.asc tag -v "v$version"
```

An SBOM ships with every release in both CycloneDX and SPDX JSON.

## Reproducibility

Two builds of one tag give the same bytes for every file you can install:
both archives, the installer, the `.deb`, the `.rpm` and the compiled helpers. Dates
come from the commit, order and owners are fixed, and the packages are built
in containers pinned by digest. With docker or podman, and Go and Rust for the
helpers, whose archives for macOS only a Mac builds:

<!-- drill: skip, release-build.yml runs both twice and compares, on every release pull request -->
```sh
bash tools/release/build-release.sh --version "$version" --output dist
bash tools/release/build-go-helpers.sh --version "$version" --output dist \
  --targets "linux/amd64 linux/arm64 windows/amd64 windows/arm64"
```

On every release and release pull request CI builds twice with these two
scripts, on two machines and in two folders, and
`tools/ci/compare-release-builds.sh` fails on any difference. The bytes also
depend on the build tools: the pinned images install the distribution's
current `rpm-build` and `dpkg`, so a rebuild months later can differ in the
packages while the archives inside agree. The SBOMs record when they were
made and are not reproducible.

## Channel notes

| Channel | File | How it is produced |
|---|---|---|
| Homebrew | `pkg/brew/dot.rb` | `release-distribute-homebrew.yml` rewrites `url` + `sha256`, opens a PR on `sebastienrousseau/homebrew-tap` |
| Scoop | `pkg/scoop/dot.json` | `release-distribute-scoop.yml` rewrites version + hashes via `jq`, opens a PR on `sebastienrousseau/scoop-bucket`; Scoop's own `checkver` update is tested against the latest release |
| AUR | `pkg/aur/PKGBUILD` | `release-distribute-aur.yml` sets `pkgver` + `sha256sums` with `tools/ci/render-route.sh aur`, regenerates `.SRCINFO`, pushes to the AUR |
| Nix | `flake.nix` | `packages.dot`, with the tools `dot` runs; `checks.dot` uses it |
| Debian / Ubuntu (`.deb`) | `pkg/deb/build-deb.sh` | `dpkg-deb` over `make install PREFIX=/usr DESTDIR=...` |
| Alpine | `pkg/alpine/APKBUILD` | `abuild` over `make install COMMAND=dot-cli`; submitted by hand |
| Nixpkgs | `pkg/nixpkgs/package.nix` | `callPackage`; submitted by hand |
| Fedora / RHEL (`.rpm`) | `pkg/rpm/dot.spec`, `pkg/rpm/build-rpm.sh` | `rpmbuild -bb` over `make install PREFIX=%{_prefix} DESTDIR=%{buildroot}` |

`install-routes.yml` builds, lints, installs, uses and removes each of them on
every release pull request.

### Per-format build commands

The files under `pkg/brew`, `pkg/scoop` and `pkg/aur` are templates: they name
no current release, and the PKGBUILD's checksum matches no archive.
`tools/ci/render-route.sh` fills one in for an archive.

**Debian, Ubuntu.** Lint with `lintian`; its errors fail our build.

<!-- drill: debian -->
```sh
sudo apt-get install -y make
tar -xzf "dot-$version.tar.gz"
bash pkg/deb/build-deb.sh --source "dot-$version" --version "$version" --output dist
sudo apt-get install -y "./dist/dotfiles-cli_${version}_all.deb"
dot --version
```

**Fedora, RHEL.** Lint with `rpmlint --strict -r pkg/rpm/dot.rpmlintrc`.

<!-- drill: fedora -->
```sh
sudo dnf install -y make rpm-build
bash pkg/rpm/build-rpm.sh --archive "dot-$version.tar.gz" --version "$version" --output dist
sudo dnf install -y "./dist/dotfiles-cli-$version-1.noarch.rpm"
dot --version
```

Every release from v0.2.577 <!-- version-sync:keep --> carries both packages,
signed and attested like the archives. Debian and Ubuntu do not package
chezmoi, so the `.deb` only suggests it: `dot` runs without it, but applying a
configuration needs it from <https://www.chezmoi.io/install/>.

**For a distribution.** Debian and Fedora build a package themselves, from
files that name the release. These two commands write them from a release
archive, and `install-routes.yml` builds and lints the result:

<!-- drill: skip, install-routes.yml runs both and lints what they write -->
```sh
bash pkg/deb/build-deb.sh --debian-dir --source "dot-$version" --version "$version" --output "dot-$version"
bash tools/ci/render-route.sh rpm pkg/rpm/dot.spec "dot-$version.tar.gz" >dotfiles-cli.spec
```

The same for CachyOS, Alpine and Nixpkgs, whose results
`tools/ci/build-distribution-package.sh` builds and uses beside Graphviz:

<!-- drill: skip, install-routes.yml runs build-distribution-package.sh for each -->
```sh
bash tools/ci/render-route.sh cachyos pkg/aur/PKGBUILD "dot-$version.tar.gz" >PKGBUILD
bash tools/ci/render-route.sh alpine pkg/alpine/APKBUILD "dot-$version.tar.gz" >APKBUILD
bash tools/ci/render-route.sh nixpkgs pkg/nixpkgs/package.nix "dot-$version.tar.gz" >package.nix
```

Submitting them is a step the maintainer takes by hand:

| Distribution | What is sent, and where |
|---|---|
| Debian | An "ITP" bug, then an upload to mentors.debian.net |
| Raspberry Pi OS | Nothing: it takes its packages from Debian |
| Fedora | A package review, with a sponsor for a first package |
| CachyOS | A pull request to `CachyOS-PKGBUILDS` |
| Alpine | A merge request to `aports`, folder `testing/dotfiles-cli` |
| Nixpkgs | A pull request with `pkgs/by-name/do/dotfiles-cli/package.nix` |

**Arch.** As root in a container, since it updates the system and adds a
`builder` user:

<!-- drill: arch -->
```sh
bash tools/ci/build-aur-package.sh "dot-$version.tar.gz"
```

**Homebrew.** It installs formulae from a tap only, so make a local one:

<!-- drill: homebrew -->
```sh
brew tap-new --no-git local/routes
bash tools/ci/render-route.sh brew pkg/brew/dot.rb "dot-$version.tar.gz" "file://$PWD/dot-$version.tar.gz" \
  >"$(brew --repository local/routes)/Formula/dot.rb"
brew install --build-from-source local/routes/dot
brew test local/routes/dot
brew audit --strict local/routes/dot
```

**Nix.**

<!-- drill: nix -->
```sh
nix flake check --print-build-logs
nix build .#dot
./result/bin/dot --version
```

**Scoop.** `render-route.sh scoop pkg/scoop/dot.json <zip> <url>` prints a
manifest that `scoop install` takes, for a zip served at that address.

### Pre-built helpers

`tools/release/build-go-helpers.sh` builds `dot-ui`, `dot-ai-tui`, `dot-mcp`
and `dot-policy` for Linux and macOS on amd64 and arm64, and the last two for
Windows. `dot-ui` is Rust ([ADR-026](adr/ADR-026-terminal-programs-in-rust.md)):
for Linux it is static, so it needs no C library; for macOS it is built on a
Mac. A release carries them as
`dot-helpers-<ver>-<os>-<arch>.tar.gz`, signed and attested, with `SOURCES`, a
digest of the source of each program, this project's licences and those of the
modules, crates and standard libraries in them (`THIRD-PARTY-LICENSES.txt`,
`RUST-LIBRARY-LICENSES.html`). They have no man pages or
completions of their own. In the Windows archives the programs end in `.exe`;
nothing installs those yet.

On Linux and macOS an apply installs its platform's archive, with or without
a compiler on the machine. mise checks the archive's GitHub build attestation; where
mise is missing, cosign checks its Sigstore signature. The apply compiles the
source instead, and prints the reason, when:

- the version is not released yet, as on a branch or in CI before a release;
- the source changed since the release, so its digest differs;
- the archive cannot be downloaded, or fails its check;
- there is neither mise nor cosign to check it with;
- `DOT_BUILD_FROM_SOURCE=1` asks for it.

Without Go, or cargo for a Rust one, it then leaves the program out and says what that costs.

If you are packaging for a distribution not listed here, please open
an issue — a link to your package will be added, and the `pkg/`
directory is the right place for the recipe to live so it stays in
lockstep with the release build.
