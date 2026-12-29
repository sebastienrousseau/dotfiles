---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migration guides

Coming from another dotfiles manager. One guide per tool, each with
real commands, a rollback path, and an honest section on what you lose
by switching. A test runs the commands of every guide, rollback included,
in a throwaway home (`tests/integration/test_migration_guides.sh`); Home
Manager, Nix and Mackup are stand-ins there.

| You use | Guide | Rough effort |
|---|---|---|
| [yadm](https://yadm.io/) | [`from-yadm.md`](from-yadm.md) | 30 min — closest model, both wrap git and template |
| [GNU Stow](https://www.gnu.org/software/stow/) | [`from-gnu-stow.md`](from-gnu-stow.md) | 1–2 h — symlink farm to managed copies is a real change |
| A bare git repo (`--git-dir=$HOME/.dotfiles`) | [`from-bare-git-repo.md`](from-bare-git-repo.md) | 45 min |
| Plain chezmoi, no framework | [`from-plain-chezmoi.md`](from-plain-chezmoi.md) | 10 min — same engine underneath |
| [Home Manager](https://nix-community.github.io/home-manager/) | [`from-home-manager.md`](from-home-manager.md) | 45 min — Nix store symlinks to writable chezmoi files |
| [Oh My Zsh](https://ohmyz.sh/) / [Prezto](https://github.com/sorin-ionescu/prezto) | [`from-oh-my-zsh-and-prezto.md`](from-oh-my-zsh-and-prezto.md) | 20 min — numbered `rc.d/` + `_cached_eval` |
| [Omarchy](https://omarchy.org/) | [`from-omarchy.md`](from-omarchy.md) | 30 min — Niri + DMS + matugen daylight theming |
| [Mackup](https://github.com/lra/mackup) | [`from-mackup.md`](from-mackup.md) | 20 min — iCloud symlinks to real files + encrypted secrets |

Upgrading between versions of *this* project is a different document:
[`../operations/MIGRATION.md`](../operations/MIGRATION.md).

## Read this first

Three facts that apply to every guide.

**chezmoi is the engine.** This project is a framework *over*
[chezmoi](https://www.chezmoi.io/), not a replacement for it. Files
live in a source tree, `chezmoi apply` renders them into `$HOME`, and
`dot` is a control plane over that. If you already know chezmoi, you
already know 80% of this.

**The installer applies this repo's defaults.** `install.sh` clones
the framework to `~/.dotfiles` and runs `chezmoi apply`, which
overwrites every file the defaults manage (`~/.bashrc`, `~/.zshrc`,
`~/.gitconfig`, much of `~/.config`) without asking. It first copies
each existing file it is about to overwrite to
`~/.dotfiles.bak.<timestamp>`, keeping its path under `$HOME`. Every
guide below still starts with your own backup, of exactly what your old
tool manages, so you can restore it on its own terms. After the install,
open a new shell so that `dot` is on your `PATH`; `dot diff` and
`dot sync --check` preview changes without writing.

**zsh reads `~/.config/zsh` here.** The framework's `~/.zshenv` sets
`ZDOTDIR`, so zsh no longer reads your `~/.zshrc`, even after you add it.
Put your own zsh lines in `~/.zshrc.local`, which runs last. The rollback
in each guide removes that `~/.zshenv`; if you had one, it is in your
backup and in `~/.dotfiles.bak.<timestamp>`.

**You can leave.** `dot config uninstall --force` removes the repo
(unless it holds changes or commits of your own), the chezmoi config
(keeping your age key), state and cache, and the dotfiles caches and logs.
Your files stay where they were applied; nothing phones home and
nothing is left behind to reinstall itself. Each guide ends with the
rollback for that specific migration.

## The shape of every migration

```sh
# 1. Back up. Always.
tar -czf ~/dotfiles-backup-$(date +%F).tar.gz -C "$HOME" \
  .bashrc .zshrc .config .gitconfig 2>/dev/null || true

# 2. Do step 1 (download and check) of docs/guides/INSTALL.md in this
#    terminal, then install the framework. This overwrites the files the defaults manage.
bash "$installer_dir/dotfiles-install.sh"

# 3. Restore your own files from the backup, then bring them under
#    management one at a time (each replaces the default for that path).
tar -xzf "$(ls -t ~/dotfiles-backup-*.tar.gz | head -n 1)" -C "$HOME" .config/nvim/init.lua
dot config add ~/.config/nvim/init.lua

# 4. Preview, then apply.
dot diff
dot sync

# 5. Check the result.
dot doctor
```

Step 3 is where the guides differ, because it depends on how your
current tool stores things.

## Choosing not to switch

Genuinely reasonable reasons to stay where you are:

- **You only symlink a handful of files and never templated anything.**
  GNU Stow is simpler and does that job well.
- **You need Windows-native support without WSL or PowerShell 7.**
- **You do not want a CLI layer.** Plain chezmoi is a smaller surface.

The case for switching is multi-machine fleets, per-host templating,
multi-shell parity, and signed/attested releases. If none of those
describe you, the migration cost may not repay itself.
