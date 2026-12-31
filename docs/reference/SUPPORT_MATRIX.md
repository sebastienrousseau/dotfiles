---
render_with_liquid: false
---

# Support Matrix

Where the dotfiles run and what CI actually exercises. Minimum versions and
their reasons are kept in [MINIMUM-TOOLCHAIN.md](../MINIMUM-TOOLCHAIN.md);
this page summarises them and must agree with it.

CI runs on the systems in [Where CI runs](#where-ci-runs), a table made from
the workflows. A system or version that is not in it is expected to work, and
nothing checks that it does.

## Operating Systems

| OS | Version | Architecture | Status |
|----|---------|-------------|--------|
| macOS | 15 (Sequoia) or later | aarch64 (Apple Silicon) | Supported, primary development platform. macOS 14 is no longer tested: GitHub retires its runner image on 2026-11-02 |
| macOS | 14 (Sonoma) or later | x86_64 (Intel) | Supported; templates handle the `/usr/local` Homebrew prefix |
| Ubuntu | 22.04 or later | x86_64 | Supported |
| Ubuntu | 22.04 or later | aarch64 | Supported |
| Debian | 12 or later | x86_64 | Supported |
| WSL2 | Ubuntu 22.04 or later | x86_64 | Supported, with a clipboard bridge |
| NixOS | 23.11 or later | x86_64, aarch64 | Supported, via the Nix flake |
| Fedora | 41 or later | x86_64 | Community |
| Arch Linux | Rolling | x86_64 | Community; AUR package published |
| Windows | 10 / 11 | x86_64 | PowerShell parity surface (see below) |

## Shells

| Shell | Minimum | Status | Coverage | Notes |
|-------|---------|--------|----------|-------|
| Fish | 4.0 | Supported | Core CLI | The shell Ghostty and Zellij start (`default_shell` in `.chezmoidata.toml`); your login shell is not changed. Native `dot`, `dm`, `da`, `dmc`, `datt`, and a cached alias bridge |
| Zsh | 5.8 | Supported | Full | All features |
| Bash | 5.0 interactive; 3.2 for the `dot` CLI and scripts | Supported | Full | The shared logic core; the CLI runs on macOS's stock `/bin/bash` 3.2 |
| Nushell | 0.98 | Supported | Core CLI | Native `d`, `dm`, `da`, `dmc`, `datt` for core workflows; complex aliases are skipped |
| PowerShell | 7.5 or later | Supported | Core CLI | Managed profile, `dot` wrapper, listing helpers and attestation aliases. CI runs PowerShell 7.6 on `windows-latest` |

## Terminal Emulators

| Terminal | Status | Notes |
|----------|--------|-------|
| Ghostty | Supported | Primary; config in `defaults/dot_config/ghostty/` |
| iTerm2 | Supported | macOS only; a Dynamic Profile is installed by `run_onchange_22-iterm2-profile.sh.tmpl` (pick the "dotfiles" profile) |
| Alacritty | Supported | Theme-driven; config in `defaults/dot_config/alacritty/` |
| Kitty | Supported | Theme-driven; config in `defaults/dot_config/kitty/` |
| WezTerm | Supported | Theme-driven; config in `defaults/dot_config/wezterm/` |
| Foot | Supported | Linux/Wayland; off by default, enabled with `features.foot`; config in `defaults/dot_config/foot/` |
| Warp | Supported | Theme-driven; deploys `~/.warp/themes/dotfiles.yaml` (pick "dotfiles" in Settings → Appearance → Themes) |
| Windows Terminal | Supported | WSL2 profile |
| tmux | Supported | Config in `defaults/dot_config/tmux/` |

## Key Tools

| Tool | Minimum | Required | Notes |
|------|---------|----------|-------|
| chezmoi | 2.75.0 | Yes | The pinned, checksum-verified version `install.sh` downloads |
| git | 2.34 | Yes | The first release with SSH commit and tag signing |
| curl | — | Yes | Used by the bootstrap installer |
| Neovim | 0.11.2 | No | Enforced by `init.lua`; the config refuses to load on older versions |
| Starship, mise, fzf, zoxide, atuin, pueue and other CLI tools | pinned | No | Versions are pinned in `mise.toml` and `mise.lock`, not held to a separate floor |
| Nix | — | No | Only for the Nix flake route |

## Where CI runs

Every system a GitHub Actions job runs on. A job that runs the tests runs
all or part of the suite; a job that installs a release installs it there and
asks it for its version. NixOS has no runner of its own: the Nix flake is built
and checked on Ubuntu.

<!-- BEGIN GENERATED: tools/docs/gen_ci_systems.py -->

| System | Architecture | Runs the tests | Installs or starts a release |
|---|---|---|---|
| AlmaLinux 10 | x86_64 | None | `install-routes.yml` |
| AlmaLinux 9 | x86_64 | None | `install-routes.yml` |
| Alpine 3.22 | x86_64 | `cross-platform-test.yml` | `install-routes.yml`, `release-install-smoke.yml` |
| Arch Linux | x86_64 | None | `install-routes.yml` |
| Debian 12 | x86_64 | None | `install-routes.yml` |
| Debian 13 | x86_64 | None | `install-routes.yml` |
| Fedora 45 | x86_64 | None | `install-routes.yml` |
| Ubuntu 22.04 | x86_64 | `cross-platform-test.yml` | `install-routes.yml` |
| Ubuntu 24.04 | aarch64 | `core-contracts.yml`, `devcontainer-prebuild.yml` | `release-build.yml` |
| Ubuntu 24.04 | x86_64 | `ci.yml`, `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml`, `nightly.yml`, `devcontainer-prebuild.yml` | `install-routes.yml`, `drill-newcomer.yml`, `release-build.yml`, `release-install-smoke.yml` |
| WSL2 (Ubuntu 24.04) | x86_64 | `cross-platform-test.yml` | None |
| Windows 11 | aarch64 | None | `release-build.yml` |
| Windows Server | x86_64 | `ci.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml` | `install-routes.yml`, `release-build.yml` |
| macOS 15 | aarch64 | `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `nightly.yml` | `release-install-smoke.yml` |
| macOS 15 | x86_64 | `nightly.yml` | `release-build.yml` |
| macOS 26 | aarch64 | `ci.yml`, `ci-enforced.yml`, `cross-platform-test.yml`, `reliability-gate.yml`, `core-contracts.yml`, `nightly.yml` | `install-routes.yml`, `drill-newcomer.yml`, `release-build.yml` |

<!-- END GENERATED -->

When each workflow runs is in [DEVELOPMENT.md](../../DEVELOPMENT.md) and in the
workflow file itself.
