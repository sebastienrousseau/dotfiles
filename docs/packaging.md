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
- `share/man/man1/dot.1` and one `dot-<domain>.1` per domain — the man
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
| `chezmoi` | 2.75.0 | **required at runtime** — the CLI is a control plane over chezmoi |
| `zsh` / `fish` / `nushell` | 5.8 / 4.0 / 0.98 | optional; only if the user wants that shell's integration |
| `jq`, `gum`, `starship`, `fzf` | any | optional; enable JSON output, rich prompts, and interactive pickers |
| `go` | 1.26 | **build/test only**: fuzz harnesses, the Go TUIs and `dot-mcp`. Not needed to build or run the package. |

Suggested dependency split for a distro package: `Depends: bash (>= 3.2),
git (>= 2.34), chezmoi (>= 2.75.0)`; `Recommends: jq, zsh`;
`Suggests: fish, nushell, gum, starship, fzf`.

## Dependency pin model

Every dependency this project *builds and tests against* is pinned,
and every pin is committed:

| Surface | Pinned by | Notes |
|---|---|---|
| Development toolchain (node, go, rust, and ~20 CLI tools) | `mise.toml` + `mise.lock` | mise is the package manager; the lock carries checksums |
| Contract checks (Python) | `requirements-contracts.txt` | Hash-pinned (`--require-hashes`-compatible), compiled from `requirements-contracts.in`. The docs build (`tools/docs/build-site.sh`) uses the standard library only. |
| Node tooling | `package.json` | Dev-only |
| Go modules (TUIs, `dot-mcp`, fuzz harnesses) | `go.mod` + `go.sum` | Verified via `go mod verify` and `govulncheck` in CI; not needed to run `dot` |
| Rust crates (`dot-ai-tui`, fuzz harnesses) | `Cargo.toml` + `Cargo.lock` | Locked with `--locked`; not needed to run `dot` |
| Nix | `flake.lock`, `nix/flake.lock` | Root flake provides the dev shell and `packages.dot` (the CLI); `nix/flake.nix` provides `packages.default` (the tools) |
| GitHub Actions | Same-commit paths for local reusable workflows; 40-hex SHA for external `uses:` | Enforced by `tools/ci/lint-reusable-pins.sh` and OpenSSF Scorecard |
| Container bases | `FROM image:tag@sha256:<digest>` | Policy in [`security/CI_PINNING.md`](security/CI_PINNING.md) |
| Binaries fetched during CI | `sha256sum -c` against a committed manifest | `security/remote-installers.sha256` |

None of these are needed to *build the package*: the release archive
is self-contained and its build has no network step. They exist so
that the tests you may want to run are reproducible.

Full provenance policy: [`supply-chain/README.md`](https://github.com/sebastienrousseau/dotfiles/blob/main/supply-chain/README.md).

## Building the package

From a release tarball (recommended — it is the attested artefact):

```sh
tar -xzf dot-<version>.tar.gz
cd dot-<version>
make install PREFIX=/usr DESTDIR="$pkgdir"
```

From a git checkout:

```sh
make                                   # generates man page + completions into build/
make install PREFIX=/usr DESTDIR="$pkgdir"
```

Both honour `PREFIX` (default `/usr/local`) and `DESTDIR`, and install
to FHS paths:

```
$(DESTDIR)$(PREFIX)/bin/dot                                  -> symlink into libexec
$(DESTDIR)$(PREFIX)/lib/dotfiles/                            program tree
$(DESTDIR)$(PREFIX)/share/man/man1/dot.1, dot-<domain>.1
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

## Testing offline

There are no vendored build dependencies to unbundle, and the checks a
packager cares about need no network:

```sh
make installcheck DESTDIR="$pkgdir"    # asserts the installed tree is complete and runs
make -C "$pkgdir" smoke                # from a release tarball: run the CLI in place
```

`installcheck` verifies the `bin` symlink resolves, the man page and
all three completions are present, the licences are installed, and the
installed binary reports the expected version and renders help — from
a sandboxed `HOME`, with no source checkout and no network.

The full suite also runs offline:

```sh
make test           # unit + regression; no network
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

Minimum a packager should do:

```sh
TAG=v0.2.577
REPO=sebastienrousseau/dotfiles

# SLSA build provenance on the tarball itself
gh attestation verify "dot-${TAG#v}.tar.gz" --repo "$REPO"

# Or, without the gh CLI: the signed manifest covering every asset
gh release download "$TAG" --repo "$REPO" \
  --pattern ALL_SHA256SUMS --pattern 'ALL_SHA256SUMS.*'
cosign verify-blob \
  --certificate ALL_SHA256SUMS.pem --signature ALL_SHA256SUMS.sig \
  --certificate-identity-regexp "^https://github.com/$REPO/" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  ALL_SHA256SUMS
sha256sum -c ALL_SHA256SUMS
```

Tags are signed with an SSH ed25519 key published in
[`KEYS.asc`](../KEYS.asc),
which is itself a `git allowed_signers` file:

```sh
git -c gpg.ssh.allowedSignersFile=KEYS.asc tag -v v0.2.577
```

An SBOM ships with every release in both CycloneDX and SPDX JSON.

## Reproducibility

The release archives are built deterministically — `tar --sort=name
--mtime='1970-01-01 00:00:00 UTC' --owner=0 --group=0 --numeric-owner
-cf - ... | gzip -n -9`, and `zip -X -D` over a normalised tree — so two
builds of the same tag produce identical bytes.

`tools/ci/check-reproducible-archive.py` verifies this in CI
(`install-routes.yml`) by staging two independent builds of `dot-<version>`
with `SOURCE_DATE_EPOCH` and asserting byte-identical SHA-256 digests for
both `.tar.gz` and `.zip`.

## Channel notes

| Channel | File | How it is produced |
|---|---|---|
| Homebrew | `pkg/brew/dot.rb` | `release-distribute-homebrew.yml` rewrites `url` + `sha256`, opens a PR on `sebastienrousseau/homebrew-tap`; audited via `brew audit --strict` in `install-routes.yml` |
| Scoop | `pkg/scoop/dot.json` | `release-distribute-scoop.yml` rewrites version + hashes via `jq`, opens a PR on `sebastienrousseau/scoop-bucket` |
| AUR | `pkg/aur/PKGBUILD` | `release-distribute-aur.yml` rewrites `pkgver` + `sha256sums`, regenerates `.SRCINFO`, pushes to the AUR; linted via `namcap` in `install-routes.yml` |
| Nix | `pkg/nix/` → `nix/flake.nix` | `packages.dot` in the root `flake.nix`; validated via `nix flake check` and `nix build .#dot` |
| Debian / Ubuntu (`.deb`) | `pkg/deb/build-deb.sh` | Native `dpkg-deb --root-owner-group --build` over `make install PREFIX=/usr DESTDIR=...`; built, installed, smoke-tested, and uninstalled in `install-routes.yml` |
| Fedora / RHEL (`.rpm`) | `pkg/rpm/dot.spec`, `pkg/rpm/build-rpm.sh` | Native `rpmbuild -bb` over `make install PREFIX=%{_prefix} DESTDIR=%{buildroot}`; built, `rpmlint`-checked, installed, smoke-tested, and removed in `install-routes.yml` |

### Per-format build commands

- **Debian (`.deb`)**: `bash pkg/deb/build-deb.sh --source dot-<ver> --version <ver> --output dist`
- **Fedora / RHEL (`.rpm`)**: `bash pkg/rpm/build-rpm.sh --archive dist/dot-<ver>.tar.gz --version <ver> --output dist`

Every release from v0.2.577 carries both packages, signed and attested like
the archives: `sudo apt install ./dotfiles-cli_<ver>_all.deb`, or
`sudo dnf install ./dotfiles-cli-<ver>-1.noarch.rpm`.

- **Arch (AUR)**: update `pkgver` and `sha256sums` in `pkg/aur/PKGBUILD`, run `makepkg --printsrcinfo > .SRCINFO` and `namcap PKGBUILD`
- **Homebrew**: `brew install --build-from-source pkg/brew/dot.rb && brew audit --strict local/routes/dot`
- **Nix**: `nix flake check && nix build .#dot`
- **Scoop**: `scoop install pkg/scoop/dot.json`

### Pre-built Go helpers

`tools/release/build-go-helpers.sh --version <ver>` builds `dot-ui`,
`dot-ai-tui`, `dot-mcp` and `dot-policy` for Linux, macOS and Windows on
amd64 and arm64. A release carries them as
`dot-helpers-<ver>-<os>-<arch>.tar.gz`, signed and attested, with `SOURCES`, a
digest of the source of each program. In the Windows archives the programs end
in `.exe`; nothing installs those yet.

On Linux and macOS an apply installs its platform's archive, with or without
Go on the machine. mise checks the archive's GitHub build attestation; where
mise is missing, cosign checks its Sigstore signature. The apply compiles the
source instead, and prints the reason, when:

- the version is not released yet, as on a branch or in CI before a release;
- the source changed since the release, so its digest differs;
- the archive cannot be downloaded, or fails its check;
- there is neither mise nor cosign to check it with;
- `DOT_BUILD_FROM_SOURCE=1` asks for it.

Without Go it then leaves the program out and says what that costs.

If you are packaging for a distribution not listed here, please open
an issue — a link to your package will be added, and the `pkg/`
directory is the right place for the recipe to live so it stays in
lockstep with the release build.
