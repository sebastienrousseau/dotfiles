---
render_with_liquid: false
---

# Feature Flags Reference

Feature flags let you turn parts of the dotfiles on or off. The defaults live in `defaults/.chezmoidata.toml` under `[features]`. Set a flag to `true` to enable it, or `false` to disable it. Changes take effect after you run `dot apply`.

## Shell and Terminal

These flags control shell behavior and terminal tools.

| Flag | Default | Description |
|------|---------|-------------|
| `alias_wrapper` | `false` | `alias` on its own draws a table in zsh (needs `gum`). |
| `dms` | `true` | Dank Material Shell and matugen configs (`~/.config/dms`, `~/.config/matugen`), deployed on Linux when `linux_desktop` is also `true`, plus DMS includes/keybinds in `niri/config.kdl`. |
| `zellij` | `false` | Deploy the Zellij multiplexer config (`~/.config/zellij`) |
| `gui_apps` | `false` | Install the GUI apps in `Brewfile.cask` on macOS `--provision`: 32 casks (terminals, editors, utilities, mactex), 6 to 17 minutes of downloads. `Brewfile.cli` is always installed. |
| `rust_dev_tools` | `false` | Build the Rust development tools on `--provision`: cargo-edit, cargo-watch, cargo-audit, cargo-outdated, cargo-expand, cargo-nextest and cargo-deny, compiled from source (about 16 minutes). |
| `extra_runtimes` | `false` | Install Java, Ruby, Zig, Deno, Bun, PowerShell, Python 3.15 and pandoc (`~/.config/mise/conf.d/20-runtimes.toml`). A host that already has them keeps them. |
| `go_dev_tools` | `false` | Build the Go development tools on `--provision`: gopls, dlv, gofumpt, goimports, govulncheck and others, compiled from source. A host that already has them keeps them. |
| `infra_tools` | `false` | Install podman, terraform, tflint, trivy, packer, vagrant and ansible on Linux, and ansible-lint, checkov and molecule on both systems. |
| `dot_ai` | `true` | The screen of `dot ai`: many agents side by side, in tmux. `false` removes the program and its source and keeps your threads. |
| `static_sites` | `false` | Deploy the static-site toolchain (ssg, pinned in `~/.config/mise/conf.d/10-static-sites.toml`) for the hosts that build the static websites. mise compiles ssg from source, about 8 minutes. |
| `ai_theme_sync` | `true` | Let `dot-theme-sync` update AI CLI appearance settings to match the theme |

Each AI CLI can be opted out on its own under `[features.ai_theme_providers]`: `codex`, `claude`, `gemini`, `agy`, `qwen`, `opencode` (all `true` by default).

## Linux Desktop

These flags gate Wayland desktop configs. Turn them on if you run a Linux desktop with Niri or another tiling compositor.

| Flag | Default | Description |
|------|---------|-------------|
| `linux_desktop` | `false` | Deploy `~/.config/environment.d`, `~/.config/mako` and the systemd user units |
| `niri` | `false` | Deploy the Niri compositor config, `start-niri` and the Wayland session file |
| `fuzzel` | `false` | Deploy the Fuzzel launcher config |
| `foot` | `false` | Deploy the Foot terminal config |
| `kanshi` | `false` | Deploy the Kanshi display profiles |

Waybar's config is always deployed on Linux.

## Hardware

No flag describes the hardware. Name the machine's preset instead: `machine = "surface-pro"` (see [PROFILES.md](PROFILES.md)).

## Per-host Services

| Flag | Default | Description |
|------|---------|-------------|
| `corral_gitea_mirror` | `false` | Linux only: deploy the nightly GitHub to Gitea mirror timer (`corralctl.timer`) and its scripts. Enable it on one machine. |
| `maintainer` | `false` | The project maintainer's own rules for AI agents, `~/Code` standards and nightly repository copy. Leave it off: the rules let an agent merge and sign off. |

## Tool Selection

| Setting | Default | Options |
|---------|---------|---------|
| `tools.node_manager` | `mise` | `mise`, `fnm`, `nvm` (read by zsh) |

## Alias Policy

| Setting | Default | Description |
|---------|---------|-------------|
| `aliases.buckets.system` | `true` | Enable system utility aliases |
| `aliases.buckets.svn` | `true` | Enable SVN aliases |
| `aliases.policy.strict_mode` | `false` | Ask before a destructive alias runs. `DOTFILES_ALIAS_STRICT_MODE=1` or `0` in the environment wins over it. |

## How to Toggle Features

You can edit flags in two places. Change `defaults/.chezmoidata.toml` in the repo to set defaults for all machines. Or override on a single machine in `~/.config/chezmoi/chezmoi.toml`:

```toml
# In ~/.config/chezmoi/chezmoi.toml
[data.features]
zellij = true
linux_desktop = true
```

Then apply:

```bash
dot apply
```
