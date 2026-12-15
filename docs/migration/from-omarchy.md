---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Omarchy

Omarchy is an opinionated Arch/Hyprland workstation distribution with
bundled theme switching and desktop defaults. This framework shares the
same workstation-distro ergonomics (Niri + DankMaterialShell + matugen
daylight theming + curated TUI toolchain) while staying cross-platform
across macOS, Ubuntu, Debian, Fedora, Arch, WSL2, and Windows.

## Concept mapping

| Omarchy | Here |
| --- | --- |
| `omarchy-theme-set` | `dot theme set <family>` (`lib/dot/theme-dms.sh`) |
| `omarchy-update` | `dot system update` |
| Hyprland + Waybar defaults | Niri + DankMaterialShell (`features.linux_desktop = true`, `features.dms = true`) |
| Pacman + AUR bootstrap | `install.sh --provision` + `pkg/aur/PKGBUILD` |

## Safe migration sequence

1. Enable Linux desktop features in `~/.config/chezmoi/chezmoi.toml` (`features.linux_desktop = true`, `features.dms = true`) and preview the diff without modifying `$HOME`:

```bash
chezmoi diff
dot doctor --json
```

2. Apply with `dot config apply` and verify desktop + wallpaper health via `dot doctor`.
