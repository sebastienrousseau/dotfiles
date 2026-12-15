---
render_with_liquid: false
---

<!-- SPDX-License-Identifier: Apache-2.0 OR MIT -->
<!-- Copyright (c) 2015-2026 Sebastien Rousseau -->

# Migrating from Home Manager

Home Manager renders your `$HOME` from Nix expressions and symlinks files
into `/nix/store`. This framework renders writable files into `$HOME` via
chezmoi while keeping Nix optional (for dev shells and `nix build .#dot`).

## Concept mapping

| Home Manager | Here |
| --- | --- |
| `home.nix` / `flake.nix` | `defaults/.chezmoidata.toml` + `defaults/` |
| `home-manager switch` | `dot config apply` |
| `home-manager build` | `chezmoi apply --dry-run` |
| `programs.<name>.enable` | `[features]` in `defaults/.chezmoidata.toml` |
| `home.packages` | `mise.toml` + `defaults/dot_config/mise/conf.d/00-dotfiles.toml` |
| `home-manager generations` | `dot system snapshot` / `dot system rollback` |

## Safe migration sequence

1. Back up your current `$HOME` files and verify what will change before touching anything:

```bash
dot config diff
dot doctor --json
```

2. Move package declarations from `home.packages` into `~/.config/mise/config.toml` (personal extras) or `00-dotfiles.toml`.
3. Once `dot doctor` reports healthy, deactivate Home Manager with `home-manager expire-generations "-0 days"` and remove the Home Manager profile hook from your shell startup.
