---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Oh My Zsh and Prezto

Oh My Zsh and Prezto load shell plugins synchronously at startup from
`~/.oh-my-zsh` or `~/.zprezto`. This framework organizes Zsh startup into
numbered modules under `ZDOTDIR/rc.d/*.zsh` with mtime-invalidated
`_cached_eval` init caches and cross-shell alias parity across Zsh, Bash,
Fish, Nushell, and PowerShell.

## Concept mapping

| Oh My Zsh / Prezto | Here |
| --- | --- |
| `~/.oh-my-zsh/plugins/` / `zstyle ':prezto:load' pmodule` | `defaults/dot_config/zsh/rc.d/*.zsh` + `defaults/.chezmoitemplates/aliases/` |
| `ZSH_THEME` / `zstyle ':prezto:module:prompt' theme` | Starship (`defaults/dot_config/starship.toml`) + `dot theme set` |
| `omz update` / `zprezto-update` | `dot system update` |
| `~/.oh-my-zsh/custom/` | Local `~/.zshrc.local` or chezmoi templates |

## Safe migration sequence

1. Inspect your active aliases and startup time before switching:

```bash
dot shell benchmark
dot doctor --json
```

2. Copy any personal aliases from `~/.oh-my-zsh/custom/*.zsh` into `~/.zshrc.local` (sourced last, untouched by updates).
3. Apply the dotfiles (`dot config apply`) and remove `~/.oh-my-zsh` or `~/.zprezto` once `dot doctor` passes.
