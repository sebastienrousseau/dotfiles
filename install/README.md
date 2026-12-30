# `install/`: bootstrap helpers, provisioning and migration

This directory holds the pieces `install.sh` (at the repo root) calls
on, and the migrations chezmoi hooks run: opt-in toolchain provisioning,
shared helpers and one-time changes to files chezmoi does not manage. The packaging templates for downstream package
managers live in [`../pkg/`](../pkg/README.md).

## Layout

| Path | Status | Purpose |
|------|--------|---------|
| `provision/` | opt-in | Toolchain provisioning: `run_once_install_{zsh,fish}.sh.tmpl`, then the numbered `run_onchange_*` scripts (`05-runtimes`, `10-darwin-packages`, `10-linux-packages`, `12-tmux-plugins`, `15-ai-cli-tools`, `20-darwin-defaults`, `20-linux-flatpak`, `25-python-tools`, `26-rust-tools`, `27-go-tools`, `30-darwin-mas`, `30-vscode-extensions`, `40-darwin-default-apps`, `50-install-fonts`). The directory sits outside `.chezmoiroot` (`defaults`), so `chezmoi apply` never runs any of it. `install.sh --provision` (or `DOTFILES_PROVISION=1`) runs the `run_once_install_*` and `run_onchange_*` scripts in sorted order, rendering `.tmpl` files with `chezmoi execute-template`. |
| `lib/` | active | Shared helpers sourced by the provisioning scripts. |
| `migrate/` | active | One-time changes outside chezmoi's reach (dot's state directories, retired mise tools, the Gemini rules link), run by the `run_*` hooks in `defaults/`. See [`migrate/README.md`](migrate/README.md). |

## Bootstrap entrypoint

The canonical install path is `install.sh` at the repo root —
**not** anything in this directory. `install.sh`:

1. Installs chezmoi if it is missing: with Homebrew when `brew` is on
   `PATH`; otherwise into `~/.local/bin` through
   `tools/ci/install-chezmoi-verified.sh` (SHA-256 pinned) when run
   from a checkout, or through the same pinned verifier embedded in
   `install.sh` when run as the standalone release installer. It never
   falls back to an unverified script. `gum` is bootstrapped in
   parallel for the UI, and its failure is ignored.
2. Backs up every file the apply is about to change or remove (every
   file `chezmoi managed` lists, when `chezmoi status` cannot tell) to
   `~/.dotfiles.bak.<ts>`, when a chezmoi config exists at this point:
   an existing `~/.dotfiles` or `~/.local/share/chezmoi` git checkout
   gets one written for it, and an earlier chezmoi setup may have one.
   On a first install there is no source yet, so the backup runs after
   the clone in step 3 instead, before anything is applied.
3. Picks the source: `~/.dotfiles` if it is a git checkout; else moves
   a git checkout at `~/.local/share/chezmoi` to `~/.dotfiles`; else
   clones the requested tag (default: the release the installer
   belongs to; `install.sh --help` names it) into `~/.dotfiles` and
   then backs up what it will overwrite, as in step 2.
4. Writes `sourceDir` into `~/.config/chezmoi/chezmoi.toml`, keeping
   the rest of an existing config, and seeds `name`, `email` and
   `signingkey` from `git config --global` when the file has no
   `[data]` table.
5. Runs `chezmoi apply` (with `--force --no-tty` under `--force`).
6. With `--provision`, runs `install/provision/` as described above,
   in a process of its own: `05-runtimes` first (mise, go, uv and the
   shell's tools), then what does not depend on each other side by side.
   It waits for them until `DOTFILES_READY_SECONDS` (150) after the
   installer started; the rest goes on in the background, writing to
   `~/.local/state/dot/provision/` (`lib/dot/provision-state.sh`), where
   `dot doctor` reads how it is doing. Without `--provision`, prints how
   to.

`--minimal` writes `profile = "minimal"` into the host's chezmoi
config and skips provisioning. A container (`/.dockerenv`,
Codespaces, Dev Containers) or `DOTFILES_MINIMAL=1` gets the minimal
profile too, and likewise skips provisioning even with `--provision`.
Run `install.sh --help` for every option.

## Distribution templates

The Homebrew formula, Scoop manifest and AUR PKGBUILD are in
`pkg/brew/`, `pkg/scoop/` and `pkg/aur/`. They are **templates** the
release pipeline rewrites per tag. End-to-end flow: signed tag pushed,
then `gh release create <tag> --verify-tag` → `release-package-dot.yml`
produces the `dot-VERSION.{tar.gz,zip}` artefacts on
`release.created` → on `release.published`, `security-release.yml`
signs SBOM + unified manifest while the three
`release-distribute-*.yml` workflows hash the new artefacts, rewrite
the per-channel template, and publish.

See `docs/operations/RELEASE_PIPELINE.md` for the full pipeline.

### Publication checklist (per channel, v0.2.503+) <!-- version-sync:keep -->

The pipeline runs automatically once the Release exists. Each
workflow also takes `workflow_dispatch` with a `release_tag` input if
you need to re-run a single channel out-of-band.

1. **Tag and create the release**:
   `git tag -s vX.Y.Z -m "Release vX.Y.Z" && git push origin vX.Y.Z`,
   then `gh release create vX.Y.Z --verify-tag`. A tag push alone
   creates no Release and starts none of the steps below.
2. **`release-package-dot.yml`** produces `dot-VERSION.tar.gz` + `.zip`, the `.deb`, the `.rpm` and the compiled helpers.
3. **`security-release.yml`** generates SBOM + Cosign sig + SLSA provenance + unified `ALL_SHA256SUMS` manifest.
4. **`release-distribute-*.yml`** fan out:
   - Homebrew: PR to `sebastienrousseau/homebrew-tap` with the regenerated `dot.rb`.
   - Scoop: PR to `sebastienrousseau/scoop-bucket` with the regenerated `dot.json` (both 64bit + arm64 point at the same zip).
   - AUR: direct push to `ssh://aur@aur.archlinux.org/dot-cli-git.git` (requires `AUR_SSH_KEY` secret and a pre-existing AUR package entry).
5. **Verify from the published channels** before announcing, once the
   tap and bucket PRs are merged. The in-repo `pkg/` files are
   templates with stale or placeholder digests, so do not install
   from them directly.

   ```sh
   # macOS / Linux
   brew install sebastienrousseau/tap/dot && dot version

   # Windows
   scoop bucket add sebastienrousseau https://github.com/sebastienrousseau/scoop-bucket
   scoop install dot; dot version

   # Arch
   paru -S dot-cli-git; dot version
   ```

## See also

- `docs/operations/RELEASE_PIPELINE.md`: the release pipeline.
- [`../pkg/README.md`](../pkg/README.md) and
  [`../pkg/VERIFY.md`](../pkg/VERIFY.md): packaging templates and
  artefact verification.
