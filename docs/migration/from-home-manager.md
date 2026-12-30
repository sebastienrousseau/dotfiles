---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Home Manager

Home Manager renders `$HOME` from Nix expressions and symlinks managed
files into `/nix/store`. This framework renders writable files into
`$HOME` via chezmoi while keeping Nix optional (for dev shells and
`nix build .#dot`).

## Concept mapping

| Home Manager | Here |
| --- | --- |
| `home.nix` / `flake.nix` | `defaults/.chezmoidata.toml` + `defaults/` |
| `home-manager switch` | `dot sync` (`dot config sync`) |
| `home-manager build` | `dot diff` (`chezmoi apply --dry-run`) |
| `programs.<name>.enable` | `[features]` in `defaults/.chezmoidata.toml` (`dot config profile show`) |
| `home.packages` | `mise.toml` + `defaults/dot_config/mise/conf.d/00-dotfiles.toml` (`dot tool list`) |
| `home-manager generations` | `dot doctor rollback status` / `dot doctor rollback` (files only) |

## 1. Back up and record your current generation

Record your active Home Manager generation and archive your files before
detaching the `/nix/store` symlinks (`-h` stores what the links point to):

```sh
home-manager generations | head -5 > ~/hm-last-generation.txt
tar -czhf ~/hm-backup-$(date +%F).tar.gz -C "$HOME" \
  .config/home-manager .bashrc .zshrc .gitconfig 2>/dev/null || true
```

## 2. Detach `/nix/store` symlinks and install

Because Home Manager places read-only symlinks in `$HOME`, deactivate
the Home Manager profile links first so chezmoi can write regular files,
then do step 1 (download and check) of `docs/guides/INSTALL.md` in this terminal and run the installer:

```sh
home-manager uninstall || true
bash "$installer_dir/dotfiles-install.sh"
```

## 3. Port packages and preview changes

Move personal package declarations from `home.packages` into
`~/.config/mise/config.toml` (or `defaults/dot_config/mise/conf.d/`),
then preview and apply:

```sh
dot diff
dot sync
dot tool install
dot doctor --json
```

## Rolling back

Remove this framework's state and activate your Home Manager
configuration again. Home Manager will not link over the real files the
framework left, so `-b` renames them to `<name>.dotfiles`:

```sh
dot config uninstall --force
rm -f ~/.zshenv    # the framework's: it points zsh at ~/.config/zsh, not ~/.zshrc
nix run home-manager/master -- switch -b dotfiles
```

## What you gain, what you lose

**Gain:** writable files in `$HOME` (apps that rewrite their own config
no longer fail on read-only `/nix/store` symlinks), cross-OS parity on
machines without Nix (macOS, Debian, Fedora, WSL2, Windows PowerShell
7.5+), fast template renders without evaluating nixpkgs, and built-in AI
agent policy/cost governance.

**Lose:** Nix's content-addressed, whole-closure atomic generations.
Each apply saves the files it changes and `dot doctor rollback` puts them
back, but packages are not part of that: toolchains are pinned by
checksum in `mise.lock`, not linked out of an immutable `/nix/store`.
