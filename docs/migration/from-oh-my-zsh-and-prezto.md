---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Oh My Zsh and Prezto

Oh My Zsh and Prezto load shell plugin trees synchronously at Zsh
startup from `~/.oh-my-zsh` or `~/.zprezto`. This framework organizes
Zsh startup into numbered modules under `ZDOTDIR/rc.d/*.zsh` with
mtime-invalidated `_cached_eval` init caches and cross-shell alias
parity across Zsh, Bash, Fish, Nushell, and PowerShell.

## Concept mapping

| Oh My Zsh / Prezto | Here |
| --- | --- |
| `~/.oh-my-zsh/plugins/` / `zstyle ':prezto:load' pmodule` | `defaults/dot_config/zsh/rc.d/*.zsh` + `defaults/.chezmoitemplates/aliases/` |
| `ZSH_THEME` / `zstyle ':prezto:module:prompt' theme` | Starship (`defaults/dot_config/starship.toml`) + `dot theme set` |
| `omz update` / `zprezto-update` | `dot system update` |
| `~/.oh-my-zsh/custom/*.zsh` | `~/.zshrc.local` (personal overrides) or `dot config edit` |
| Manual `time zsh -i -c exit` | `dot doctor perf measure` / `dot shell status` |

## 1. Back up custom plugins and aliases

Archive your existing Zsh setup and any custom snippets under
`~/.oh-my-zsh/custom` or `~/.zpreztorc`:

```sh
tar -czf ~/zsh-framework-backup-$(date +%F).tar.gz -C "$HOME" \
  .zshrc .zpreztorc .zshenv .zprofile .oh-my-zsh/custom 2>/dev/null || true
```

## 2. Install and preserve personal overrides

Run the verified release installer (`docs/guides/INSTALL.md`), then move
machine-local aliases or exports into `~/.zshrc.local`, which runs last
and stays untouched across framework updates:

```sh
bash "$installer_dir/dotfiles-install.sh"
cp ~/.oh-my-zsh/custom/*.zsh ~/.zshrc.local 2>/dev/null || true
dot shell update --prewarm
```

## 3. Benchmark startup and clean up old trees

Verify alias health and interactive startup latency before deleting the
legacy plugin directory:

```sh
dot shell status
dot shell alias check
dot doctor perf measure
dot doctor --json
rm -rf ~/.oh-my-zsh ~/.zprezto
```

## Rolling back

Restore your archived Zsh files and remove the framework:

```sh
dot config uninstall --force
tar -xzf ~/zsh-framework-backup-<date>.tar.gz -C "$HOME"
exec zsh -l
```

## What you gain, what you lose

**Gain:** ~50 ms interactive Zsh startup via `_cached_eval`, identical
aliases and prompt semantics across Zsh, Bash, Fish, Nushell, and
PowerShell, full workstation + toolchain management via `mise`, and
automated health/drift diagnostics (`dot doctor`).

**Lose:** the Oh My Zsh community plugin catalog (`plugins=(...)`
one-liners for hundreds of niche vendor wrappers). Equivalent aliases
ship in `defaults/.chezmoitemplates/aliases/` (`dot shell alias list`),
and bespoke wrappers live in `~/.zshrc.local`.
