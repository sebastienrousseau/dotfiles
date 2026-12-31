---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Omarchy

Omarchy is an opinionated Arch and Hyprland workstation setup with
bundled theme switching and desktop defaults. This framework provides
comparable workstation-distro ergonomics (Niri + DankMaterialShell +
matugen daylight palettes + curated TUI and AI agent toolchain) while
remaining cross-platform across Arch, Fedora, Debian, Ubuntu, macOS,
WSL2, and Windows.

## Concept mapping

| Omarchy | Here |
| --- | --- |
| `omarchy-theme-set` | `dot theme set` (`plugins/theme/libexec/sync/dms.sh`) |
| `omarchy-update` | `dot system update` |
| Hyprland + Waybar desktop defaults | Niri + DankMaterialShell (`features.linux_desktop = true`, `features.dms = true`) |
| Arch-only `pacman` / AUR scripts | `install.sh --provision` + `pkg/{aur,deb,rpm,brew,nix,scoop}` |
| Pre-installed coding CLIs | `dot ai install` + enforced pre-tool policy hooks (`dot cli hook install`) |

## 1. Back up your current `~/.config`

Archive your Omarchy configuration before applying the new desktop and
shell defaults:

```sh
tar -czf ~/omarchy-backup-$(date +%F).tar.gz -C "$HOME" \
  .config .local/share/omarchy .bashrc .zshrc 2>/dev/null || true
```

## 2. Install and enable the Linux desktop profile

Do step 1 (download and check) of `docs/guides/INSTALL.md` in this terminal and run the installer, enable
the Linux desktop and DMS feature flags in
`~/.config/chezmoi/chezmoi.toml`, and preview the rendered diff before
applying:

```sh
bash "$installer_dir/dotfiles-install.sh"
dot config profile show
dot diff
dot sync
```

## 3. Apply a theme and verify workstation health

```sh
dot theme list
dot theme set maui-dark
dot doctor --json
```

## Rolling back

Uninstall the framework and restore your archived Omarchy tree:

```sh
dot config uninstall --force
rm -f ~/.zshenv    # the framework's: it points zsh at ~/.config/zsh, not ~/.zshrc
tar -xzf "$(ls -t ~/omarchy-backup-*.tar.gz | head -n 1)" -C "$HOME"
```

## What you gain, what you lose

**Gain:** one configuration repository that works across your Arch
desktop, macOS laptop, Ubuntu/Fedora servers, and WSL2 environments;
signed and attested releases; enforced AI agent policy and spend
reporting (`dot ai policy show`, `dot ai cost show`); and rollbackable
health checks (`dot doctor`).

**Lose:** Omarchy's full-ISO Arch Linux installer and Hyprland-specific
window-rule presets (this framework's primary Wayland compositor target
is Niri with DankMaterialShell, though your existing `~/.config/hypr`
can be added via `dot config add ~/.config/hypr`).
